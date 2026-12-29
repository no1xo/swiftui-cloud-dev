import Foundation

enum OpenAIChatToolClientError: Error, Equatable, LocalizedError {
    case unsupportedProvider
    case invalidRequest
    case credentialUnavailable
    case invalidResponse
    case httpStatus(Int)
    case responseTooLarge

    var errorDescription: String? {
        switch self {
        case .unsupportedProvider: return "Bu bağlantı OpenAI Chat Completions protokolünü desteklemiyor."
        case .invalidRequest: return "Chat Completions isteği geçersiz."
        case .credentialUnavailable: return "API anahtarı Keychain'den okunamadı."
        case .invalidResponse: return "Sağlayıcı geçerli bir HTTP yanıtı döndürmedi."
        case .httpStatus(let status): return "Sağlayıcı isteği HTTP \(status) hatasıyla reddetti."
        case .responseTooLarge: return "Sağlayıcı yanıtı güvenli boyut sınırını aşıyor."
        }
    }
}

protocol OpenAIChatToolTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

/// Production transport with ephemeral networking, redirect rejection and a streaming response cap.
struct URLSessionOpenAIChatToolTransport: OpenAIChatToolTransport {
    static let maximumResponseBytes = 1 * 1_024 * 1_024
    private let session: URLSession

    init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.urlCache = nil
            configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
            configuration.httpCookieStorage = nil
            self.session = URLSession(
                configuration: configuration,
                delegate: RejectingRedirectDelegate(),
                delegateQueue: nil
            )
        }
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw OpenAIChatToolClientError.invalidResponse
        }
        if response.expectedContentLength > Int64(Self.maximumResponseBytes) {
            throw OpenAIChatToolClientError.responseTooLarge
        }

        var data = Data()
        do {
            for try await byte in bytes {
                guard data.count < Self.maximumResponseBytes else {
                    throw OpenAIChatToolClientError.responseTooLarge
                }
                data.append(byte)
            }
        } catch let error as OpenAIChatToolClientError {
            throw error
        }
        return (data, http)
    }
}

/// Sends one non-streaming Chat Completions request and decodes any returned tool calls.
/// Tool execution and approval remain the responsibility of the orchestration layer.
struct OpenAIChatToolClient {
    private let credentialStore: any CredentialStoring
    private let transport: any OpenAIChatToolTransport
    private let adapter = OpenAIChatToolAdapter()

    init(
        credentialStore: any CredentialStoring = KeychainCredentialStore(),
        transport: any OpenAIChatToolTransport = URLSessionOpenAIChatToolTransport()
    ) {
        self.credentialStore = credentialStore
        self.transport = transport
    }

    func requestToolCalls(
        connection: ProviderConnection,
        modelID: String,
        messages: ToolJSONValue,
        tools: [ToolDefinition]
    ) async throws -> [ToolCall] {
        guard connection.provider == .openAI || connection.provider == .openAICompatible,
              connection.isReadyForRequests,
              connection.authentication == .bearerToken else {
            throw OpenAIChatToolClientError.unsupportedProvider
        }
        guard !modelID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              case .array = messages else {
            throw OpenAIChatToolClientError.invalidRequest
        }
        guard let reference = connection.credentialReference,
              let apiKey = try? credentialStore.read(reference: reference) else {
            throw OpenAIChatToolClientError.credentialUnavailable
        }

        let toolEnvelope = try adapter.encodeToolDefinitions(tools)
        guard let envelope = try JSONSerialization.jsonObject(with: toolEnvelope) as? [String: Any],
              let encodedTools = envelope["tools"] else {
            throw OpenAIChatToolClientError.invalidRequest
        }

        let body: [String: Any] = [
            "model": modelID,
            "messages": try JSONSerialization.jsonObject(with: JSONEncoder().encode(messages)),
            "tools": encodedTools,
            "tool_choice": "auto"
        ]
        let bodyData = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        guard bodyData.count <= OpenAIChatToolAdapter.maximumRequestBytes else {
            throw OpenAIChatToolAdapterError.requestTooLarge
        }

        guard let baseURL = connection.baseURL,
              var components = URLComponents(string: baseURL),
              let scheme = components.scheme?.lowercased(),
              let host = components.host else {
            throw OpenAIChatToolClientError.invalidRequest
        }
        let loopback = host == "localhost" || host == "127.0.0.1" || host == "::1"
        guard scheme == "https" || (scheme == "http" && loopback) else {
            throw OpenAIChatToolClientError.invalidRequest
        }
        let basePath = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        components.path = basePath + "/chat/completions"
        guard let url = components.url else {
            throw OpenAIChatToolClientError.invalidRequest
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.httpBody = bodyData
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await transport.send(request)
        guard data.count <= OpenAIChatToolAdapter.maximumResponseBytes else {
            throw OpenAIChatToolClientError.responseTooLarge
        }
        guard (200..<300).contains(response.statusCode) else {
            throw OpenAIChatToolClientError.httpStatus(response.statusCode)
        }
        return try adapter.decodeToolCalls(from: data)
    }
}
