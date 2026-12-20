import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum OpenAIStreamingTransportEvent: Sendable {
    case response(statusCode: Int, headers: [String: String])
    case line(String)
}

protocol OpenAIStreamingTransport: Sendable {
    func events(for request: URLRequest) -> AsyncThrowingStream<OpenAIStreamingTransportEvent, Error>
}

/// URLSession SSE transport. It yields complete lines and cancels the underlying
/// request when the consumer terminates the stream.
struct URLSessionOpenAIStreamingTransport: OpenAIStreamingTransport {
    static let maximumResponseBytes = 2 * 1_024 * 1_024
    static let maximumLineBytes = 256 * 1_024

    func events(for request: URLRequest) -> AsyncThrowingStream<OpenAIStreamingTransportEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                let configuration = URLSessionConfiguration.ephemeral
                configuration.urlCache = nil
                configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
                configuration.httpCookieStorage = nil
                configuration.httpShouldSetCookies = false
                let session = URLSession(
                    configuration: configuration,
                    delegate: OpenAIRejectRedirects(),
                    delegateQueue: nil
                )
                defer { session.invalidateAndCancel() }

                do {
                    let (bytes, response) = try await session.bytes(for: request)
                    guard let http = response as? HTTPURLResponse else {
                        throw InferenceEngineError.invalidResponse
                    }
                    let headers = Dictionary(
                        http.allHeaderFields.compactMap { key, value -> (String, String)? in
                            guard let key = key as? String else { return nil }
                            return (key.lowercased(), String(describing: value))
                        },
                        uniquingKeysWith: { first, _ in first }
                    )
                    continuation.yield(.response(statusCode: http.statusCode, headers: headers))

                    var totalBytes = 0
                    for try await line in bytes.lines {
                        try Task.checkCancellation()
                        let lineBytes = line.utf8.count + 1
                        guard lineBytes <= Self.maximumLineBytes,
                              totalBytes <= Self.maximumResponseBytes - lineBytes else {
                            throw InferenceEngineError.invalidResponse
                        }
                        totalBytes += lineBytes
                        continuation.yield(.line(line))
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish(throwing: CancellationError())
                } catch let error as InferenceEngineError {
                    continuation.finish(throwing: error)
                } catch {
                    continuation.finish(throwing: InferenceEngineError.networkUnavailable)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

private final class OpenAIRejectRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

/// OpenAI Chat Completions streaming adapter. Provider-native JSON and SSE
/// details are contained here; only app-owned InferenceEvent values escape.
struct OpenAIChatCompletionsEngine: InferenceEngine {
    let identifier = "openai-chat-completions"

    private let connection: ProviderConnection
    private let credentialStore: any CredentialStoring
    private let transport: any OpenAIStreamingTransport

    init(
        connection: ProviderConnection,
        credentialStore: any CredentialStoring,
        transport: any OpenAIStreamingTransport = URLSessionOpenAIStreamingTransport()
    ) {
        self.connection = connection
        self.credentialStore = credentialStore
        self.transport = transport
    }

    func stream(for request: InferenceRequest) -> AsyncThrowingStream<InferenceEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await perform(request, yielding: continuation)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func perform(
        _ request: InferenceRequest,
        yielding continuation: AsyncThrowingStream<InferenceEvent, Error>.Continuation
    ) async throws {
        guard request.validationError == nil,
              case .remote(let connectionID, let provider, let modelID) = request.model,
              connectionID == connection.id,
              provider == .openAI || provider == .openAICompatible,
              connection.provider == provider,
              connection.validationError == nil,
              connection.authentication == .bearerToken else {
            throw InferenceEngineError.unsupportedRequest
        }
        guard let credentialReference = connection.credentialReference,
              let apiKey = try? credentialStore.read(reference: credentialReference),
              !apiKey.isEmpty else {
            throw InferenceEngineError.authenticationRequired
        }

        let url = try endpointURL()
        let body: Data
        do {
            body = try makeRequestBody(request, modelID: modelID)
        } catch {
            throw InferenceEngineError.unsupportedRequest
        }
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.timeoutInterval = 120
        urlRequest.httpBody = body
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        urlRequest.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")

        var receivedResponse = false
        var sseData: [String] = []
        var toolFragments: [Int: ToolCallFragment] = [:]
        var finishReason: InferenceFinishReason?
        var receivedDone = false

        for try await event in transport.events(for: urlRequest) {
            try Task.checkCancellation()
            switch event {
            case .response(let statusCode, let headers):
                guard !receivedResponse else { throw InferenceEngineError.invalidResponse }
                receivedResponse = true
                guard (200..<300).contains(statusCode) else {
                    throw Self.mapHTTPError(statusCode: statusCode, headers: headers)
                }
            case .line(let line):
                guard receivedResponse else { throw InferenceEngineError.invalidResponse }
                if line.isEmpty {
                    if !sseData.isEmpty {
                        let payload = sseData.joined(separator: "\n")
                        sseData.removeAll(keepingCapacity: true)
                        if payload == "[DONE]" {
                            receivedDone = true
                            continue
                        }
                        try Self.consume(
                            payload,
                            toolFragments: &toolFragments,
                            finishReason: &finishReason,
                            continuation: continuation
                        )
                    }
                } else if line.hasPrefix("data:") {
                    let value = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                    sseData.append(value)
                    guard sseData.reduce(0, { $0 + $1.utf8.count }) <= 512 * 1_024 else {
                        throw InferenceEngineError.invalidResponse
                    }
                } else if line.hasPrefix("event:") || line.hasPrefix(":") || line.hasPrefix("id:") || line.hasPrefix("retry:") {
                    continue
                } else {
                    throw InferenceEngineError.invalidResponse
                }
            }
            if receivedDone { break }
        }

        guard receivedResponse, let finishReason else {
            throw InferenceEngineError.invalidResponse
        }
        let toolIndexes = toolFragments.keys.sorted()
        guard toolIndexes.isEmpty || (finishReason == .toolCalls && toolIndexes == Array(0..<toolIndexes.count)) else {
            throw InferenceEngineError.invalidResponse
        }
        for index in toolIndexes {
            guard let fragment = toolFragments[index],
                  let call = fragment.build() else {
                throw InferenceEngineError.invalidResponse
            }
            continuation.yield(.toolCall(call))
        }
        continuation.yield(.completed(finishReason))
    }

    private func endpointURL() throws -> URL {
        guard let baseURL = connection.baseURL,
              var components = URLComponents(string: baseURL),
              let scheme = components.scheme?.lowercased(),
              let host = components.host else {
            throw InferenceEngineError.unsupportedRequest
        }
        let loopback = host == "localhost" || host == "127.0.0.1" || host == "::1"
        guard scheme == "https" || (scheme == "http" && loopback),
              components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil else {
            throw InferenceEngineError.unsupportedRequest
        }
        let basePath = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        components.path = basePath + "/chat/completions"
        guard let url = components.url else { throw InferenceEngineError.unsupportedRequest }
        return url
    }

    private func makeRequestBody(_ request: InferenceRequest, modelID: String) throws -> Data {
        let messages: [[String: Any]] = try request.messages.map { message in
            var value: [String: Any] = [
                "role": message.role.rawValue,
                "content": message.content
            ]
            if let callID = message.toolCallID {
                value["tool_call_id"] = callID
            }
            if !message.toolCalls.isEmpty {
                value["tool_calls"] = message.toolCalls.map { call in
                    [
                        "id": call.callID,
                        "type": "function",
                        "function": [
                            "name": call.name,
                            "arguments": Self.jsonString(call.arguments)
                        ]
                    ] as [String: Any]
                }
            }
            return value
        }

        var body: [String: Any] = [
            "model": modelID,
            "messages": messages,
            "stream": true,
            "stream_options": ["include_usage": true],
            "max_tokens": request.configuration.maximumOutputTokens,
            "temperature": request.configuration.temperature
        ]
        if !request.tools.isEmpty {
            let envelope = try OpenAIChatToolAdapter().encodeToolDefinitions(request.tools)
            guard let decoded = try JSONSerialization.jsonObject(with: envelope) as? [String: Any],
                  let tools = decoded["tools"] else {
                throw InferenceEngineError.unsupportedRequest
            }
            body["tools"] = tools
            body["tool_choice"] = "auto"
        }
        let data = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        guard data.count <= OpenAIChatToolAdapter.maximumRequestBytes else {
            throw InferenceEngineError.unsupportedRequest
        }
        return data
    }

    private static func jsonString(_ value: ToolJSONValue) -> String {
        guard let data = try? JSONEncoder().encode(value) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }

    private static func consume(
        _ payload: String,
        toolFragments: inout [Int: ToolCallFragment],
        finishReason: inout InferenceFinishReason?,
        continuation: AsyncThrowingStream<InferenceEvent, Error>.Continuation
    ) throws {
        guard let data = payload.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw InferenceEngineError.invalidResponse
        }
        if let usage = root["usage"] as? [String: Any] {
            let prompt = usage["prompt_tokens"] as? Int
            let completion = usage["completion_tokens"] as? Int
            let details = usage["prompt_tokens_details"] as? [String: Any]
            let cached = details?["cached_tokens"] as? Int
            let value = InferenceUsage(inputTokens: prompt, outputTokens: completion, cacheReadTokens: cached)
            guard value.isValid else { throw InferenceEngineError.invalidResponse }
            continuation.yield(.usage(value))
        }
        guard let choices = root["choices"] as? [[String: Any]] else {
            if root["usage"] != nil { return }
            throw InferenceEngineError.invalidResponse
        }
        guard choices.count <= 1 else { throw InferenceEngineError.invalidResponse }
        guard let choice = choices.first else { return }
        if let delta = choice["delta"] as? [String: Any] {
            if let content = delta["content"] as? String, !content.isEmpty {
                continuation.yield(.textDelta(content))
            }
            if let fragments = delta["tool_calls"] as? [[String: Any]] {
                for item in fragments {
                    guard let index = item["index"] as? Int, (0..<OpenAIChatToolAdapter.maximumToolCalls).contains(index) else {
                        throw InferenceEngineError.invalidResponse
                    }
                    var fragment = toolFragments[index] ?? ToolCallFragment()
                    if let id = item["id"] as? String { fragment.id += id }
                    if let function = item["function"] as? [String: Any] {
                        if let name = function["name"] as? String { fragment.name += name }
                        if let arguments = function["arguments"] as? String { fragment.arguments += arguments }
                    }
                    guard fragment.id.utf8.count <= OpenAIChatToolAdapter.maximumCallIDBytes,
                          fragment.name.utf8.count <= 64,
                          fragment.arguments.utf8.count <= ToolSchemaValidator.maximumArgumentBytes else {
                        throw InferenceEngineError.invalidResponse
                    }
                    toolFragments[index] = fragment
                }
            }
        }
        if let reason = choice["finish_reason"] as? String {
            switch reason {
            case "stop": finishReason = .stop
            case "length": finishReason = .length
            case "tool_calls": finishReason = .toolCalls
            case "content_filter": finishReason = .other
            default: throw InferenceEngineError.invalidResponse
            }
        }
    }

    private static func mapHTTPError(statusCode: Int, headers: [String: String]) -> InferenceEngineError {
        let retry = headers["retry-after"].flatMap { Int($0) }.flatMap(InferenceRetryAfter.init(seconds:))
        switch statusCode {
        case 401, 403: return .authenticationRequired
        case 404: return .modelNotFound
        case 429: return .rateLimited(retryAfter: retry)
        case 500...599: return .serviceUnavailable(retryAfter: retry)
        case 400...499: return .unsupportedRequest
        default: return .invalidResponse
        }
    }
}

private struct ToolCallFragment {
    var id = ""
    var name = ""
    var arguments = ""

    func build() -> ToolCall? {
        guard !id.isEmpty, !name.isEmpty,
              let data = arguments.data(using: .utf8),
              let value = try? JSONDecoder().decode(ToolJSONValue.self, from: data),
              case .object = value else {
            return nil
        }
        return ToolCall(callID: id, name: name, arguments: value)
    }
}
