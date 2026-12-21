import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import SwiftUICloudDevCore

private struct EngineCredentialStore: CredentialStoring {
    let secret: String
    func save(_ credential: String, reference: String) throws -> String { reference }
    func read(reference: String) throws -> String { secret }
    func delete(reference: String) throws {}
}

private struct StubOpenAIStreamingTransport: OpenAIStreamingTransport {
    let eventsToSend: [OpenAIStreamingTransportEvent]
    private let captured: RequestCapture

    init(_ events: [OpenAIStreamingTransportEvent], capture: RequestCapture = RequestCapture()) {
        eventsToSend = events
        captured = capture
    }

    func events(for request: URLRequest) -> AsyncThrowingStream<OpenAIStreamingTransportEvent, Error> {
        captured.store(request)
        return AsyncThrowingStream { continuation in
            for event in eventsToSend { continuation.yield(event) }
            continuation.finish()
        }
    }

    func request() -> URLRequest? { captured.value }
}

private final class RequestCapture: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: URLRequest?

    func store(_ request: URLRequest) {
        lock.lock()
        stored = request
        lock.unlock()
    }

    var value: URLRequest? {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }
}


private final class CancellationAwareOpenAIStreamingTransport: OpenAIStreamingTransport, @unchecked Sendable {
    let started = XCTestExpectation(description: "OpenAI transport stream started")
    let terminated = XCTestExpectation(description: "OpenAI transport stream terminated")
    let consumerFinished = XCTestExpectation(description: "OpenAI stream consumer finished")
    let consumerCancelled = XCTestExpectation(description: "OpenAI stream consumer observed cancellation")

    func events(for request: URLRequest) -> AsyncThrowingStream<OpenAIStreamingTransportEvent, Error> {
        AsyncThrowingStream { continuation in
            continuation.onTermination = { @Sendable _ in
                self.terminated.fulfill()
            }
            self.started.fulfill()
        }
    }
}

final class OpenAIChatCompletionsEngineTests: XCTestCase {
    private func connection() -> ProviderConnection {
        ProviderConnection(
            name: "OpenAI test",
            provider: .openAI,
            credentialReference: "keychain-ref"
        )
    }

    private func request(_ connection: ProviderConnection, tools: [ToolDefinition] = []) -> InferenceRequest {
        InferenceRequest(
            conversationID: UUID(),
            model: .remote(connectionID: connection.id, provider: .openAI, modelID: "gpt-test"),
            messages: [
                InferenceMessage(role: .system, content: "Be precise."),
                InferenceMessage(role: .user, content: "Hello")
            ],
            configuration: .defaults,
            tools: tools
        )
    }

    func testStreamsTextUsageAndReassembledToolCall() async throws {
        let lines = [
            #"data: {"choices":[{"index":0,"delta":{"role":"assistant","content":"Hello"}}]}"#,
            "",
            #"data: {"choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"id":"call_1","type":"function","function":{"name":"lookup","arguments":"{\"query\":"}}]}}]}"#,
            "",
            #"data: {"choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"function":{"arguments":"\"swift\"}"}}]}}]}"#,
            "",
            #"data: {"choices":[{"index":0,"delta":{},"finish_reason":"tool_calls"}]}"#,
            "",
            #"data: {"choices":[],"usage":{"prompt_tokens":12,"completion_tokens":7,"prompt_tokens_details":{"cached_tokens":2}}}"#,
            "",
            "data: [DONE]",
            ""
        ]
        let events = [OpenAIStreamingTransportEvent.response(statusCode: 200, headers: ["content-type": "text/event-stream"])]
            + lines.map(OpenAIStreamingTransportEvent.line)
        let selectedConnection = connection()
        let transport = StubOpenAIStreamingTransport(events)
        let engine = OpenAIChatCompletionsEngine(
            connection: selectedConnection,
            credentialStore: EngineCredentialStore(secret: "secret-do-not-log"),
            transport: transport
        )

        var received: [InferenceEvent] = []
        for try await event in engine.stream(for: request(selectedConnection)) {
            received.append(event)
        }

        XCTAssertTrue(received.contains(.textDelta("Hello")))
        XCTAssertTrue(received.contains(.usage(InferenceUsage(inputTokens: 12, outputTokens: 7, cacheReadTokens: 2))))
        XCTAssertTrue(received.contains(.toolCall(ToolCall(
            callID: "call_1",
            name: "lookup",
            arguments: .object(["query": .string("swift")])
        ))))
        XCTAssertEqual(received.last, .completed(.toolCalls))

        let sent = try XCTUnwrap(transport.request())
        XCTAssertEqual(sent.httpMethod, "POST")
        XCTAssertEqual(sent.url?.absoluteString, "https://api.openai.com/v1/chat/completions")
        XCTAssertEqual(sent.value(forHTTPHeaderField: "Authorization"), "Bearer secret-do-not-log")
        let body = try XCTUnwrap(sent.httpBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["stream"] as? Bool, true)
        XCTAssertNil(json["max_completion_tokens"])
        XCTAssertFalse(String(decoding: body, as: UTF8.self).contains("secret-do-not-log"))
    }

    func testSupportedImageAttachmentIsEncodedAsBase64DataURL() async throws {
        let selectedConnection = connection()
        let attachment = ChatAttachment(
            fileName: "private-case-notes-photo.png",
            mimeType: "image/png",
            kind: .image,
            data: Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        )
        let inferenceRequest = InferenceRequest(
            conversationID: UUID(),
            model: .remote(
                connectionID: selectedConnection.id,
                provider: .openAI,
                modelID: "gpt-vision-test"
            ),
            messages: [
                InferenceMessage(
                    role: .user,
                    content: "Describe this image.",
                    attachments: [attachment]
                )
            ],
            configuration: .defaults,
            modalityCapabilities: ModelModalityCapabilities(
                images: .supported,
                videos: .unknown,
                documents: .unknown
            )
        )
        let transport = StubOpenAIStreamingTransport([
            .response(statusCode: 200, headers: ["content-type": "text/event-stream"]),
            .line(#"data: {"choices":[{"index":0,"delta":{},"finish_reason":"stop"}]}"#),
            .line(""),
            .line("data: [DONE]"),
            .line("")
        ])
        let engine = OpenAIChatCompletionsEngine(
            connection: selectedConnection,
            credentialStore: EngineCredentialStore(secret: "key"),
            transport: transport
        )

        for try await _ in engine.stream(for: inferenceRequest) {}
        let body = try XCTUnwrap(transport.request()?.httpBody)
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let messages = try XCTUnwrap(root["messages"] as? [[String: Any]])
        let parts = try XCTUnwrap(messages.first?["content"] as? [[String: Any]])
        XCTAssertEqual(parts.first?["type"] as? String, "text")
        XCTAssertEqual(parts.last?["type"] as? String, "image_url")
        let image = try XCTUnwrap(parts.last?["image_url"] as? [String: Any])
        XCTAssertEqual(image["url"] as? String, "data:image/png;base64,iVBORw0KGgo=")
        XCTAssertFalse(String(decoding: body, as: UTF8.self).contains("private-case-notes-photo.png"))
    }

    func testUnknownImageCapabilityFailsClosedBeforeTransport() async {
        let selectedConnection = connection()
        let attachment = ChatAttachment(
            fileName: "photo.png",
            mimeType: "image/png",
            kind: .image,
            data: Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        )
        let inferenceRequest = InferenceRequest(
            conversationID: UUID(),
            model: .remote(
                connectionID: selectedConnection.id,
                provider: .openAI,
                modelID: "gpt-unknown-vision"
            ),
            messages: [InferenceMessage(role: .user, content: "Describe this.", attachments: [attachment])],
            configuration: .defaults
        )
        let transport = StubOpenAIStreamingTransport([])
        let engine = OpenAIChatCompletionsEngine(
            connection: selectedConnection,
            credentialStore: EngineCredentialStore(secret: "key"),
            transport: transport
        )

        do {
            for try await _ in engine.stream(for: inferenceRequest) {}
            XCTFail("Unknown image capability must be rejected.")
        } catch {
            XCTAssertEqual(error as? InferenceEngineError, .unsupportedRequest)
        }
        XCTAssertNil(transport.request())
    }

    func testOpenAIChatCompletionsRejectsDocumentsEvenIfModelClaimsSupport() async {
        let selectedConnection = connection()
        let attachment = ChatAttachment(
            fileName: "notes.txt",
            mimeType: "text/plain",
            kind: .document,
            data: Data("notes".utf8)
        )
        let inferenceRequest = InferenceRequest(
            conversationID: UUID(),
            model: .remote(
                connectionID: selectedConnection.id,
                provider: .openAI,
                modelID: "gpt-document-test"
            ),
            messages: [InferenceMessage(role: .user, content: "Summarize.", attachments: [attachment])],
            configuration: .defaults,
            modalityCapabilities: ModelModalityCapabilities(
                images: .unsupported,
                videos: .unsupported,
                documents: .supported
            )
        )
        let transport = StubOpenAIStreamingTransport([])
        let engine = OpenAIChatCompletionsEngine(
            connection: selectedConnection,
            credentialStore: EngineCredentialStore(secret: "key"),
            transport: transport
        )

        do {
            for try await _ in engine.stream(for: inferenceRequest) {}
            XCTFail("The current adapter does not implement document encoding.")
        } catch {
            XCTAssertEqual(error as? InferenceEngineError, .unsupportedRequest)
        }
        XCTAssertNil(transport.request())
    }

    func testStreamingSessionDelegateRejectsCrossHostRedirects() {
        let sourceURL = URL(string: "https://api.example.test/v1/chat/completions")!
        let destinationURL = URL(string: "https://attacker.example.test/collect")!
        let sourceRequest = URLRequest(url: sourceURL)
        let destinationRequest = URLRequest(url: destinationURL)
        let response = HTTPURLResponse(
            url: sourceURL,
            statusCode: 302,
            httpVersion: "HTTP/1.1",
            headerFields: ["Location": destinationURL.absoluteString]
        )!

        var continuation: AsyncThrowingStream<OpenAIStreamingTransportEvent, Error>.Continuation!
        let stream = AsyncThrowingStream<OpenAIStreamingTransportEvent, Error> {
            continuation = $0
        }
        let session = URLSession(configuration: .ephemeral)
        let task = session.dataTask(with: sourceRequest)
        let delegate = OpenAIStreamingSessionDelegate(
            continuation: continuation,
            delegateQueue: OperationQueue()
        )
        var redirectedRequest: URLRequest? = destinationRequest
        defer {
            continuation.finish()
            task.cancel()
            session.invalidateAndCancel()
            _ = stream
        }

        delegate.urlSession(
            session,
            task: task,
            willPerformHTTPRedirection: response,
            newRequest: destinationRequest
        ) { redirectedRequest = $0 }

        XCTAssertNil(redirectedRequest)
    }

    func testMapsProviderContextLimitErrorSeparatelyFromGenericBadRequest() async {
        let selectedConnection = connection()
        let body = #"{"error":{"message":"This model's maximum context length is 8192 tokens. You requested 9000 tokens.","type":"invalid_request_error","param":"messages","code":"context_length_exceeded"}}"#
        let engine = OpenAIChatCompletionsEngine(
            connection: selectedConnection,
            credentialStore: EngineCredentialStore(secret: "key"),
            transport: StubOpenAIStreamingTransport([
                .response(statusCode: 400, headers: ["content-type": "application/json"]),
                .line(body)
            ])
        )

        do {
            for try await _ in engine.stream(for: request(selectedConnection)) {}
            XCTFail("Expected a typed context-window failure")
        } catch {
            XCTAssertEqual(error as? InferenceEngineError, .contextWindowExceeded)
        }
    }

    func testUnrecognizedBadRequestRemainsUnsupportedRequest() async {
        let selectedConnection = connection()
        let body = #"{"error":{"message":"Invalid parameter: temperature","type":"invalid_request_error","code":"invalid_parameter"}}"#
        let engine = OpenAIChatCompletionsEngine(
            connection: selectedConnection,
            credentialStore: EngineCredentialStore(secret: "key"),
            transport: StubOpenAIStreamingTransport([
                .response(statusCode: 400, headers: ["content-type": "application/json"]),
                .line(body)
            ])
        )

        do {
            for try await _ in engine.stream(for: request(selectedConnection)) {}
            XCTFail("Expected a generic unsupported-request failure")
        } catch {
            XCTAssertEqual(error as? InferenceEngineError, .unsupportedRequest)
        }
    }

    private func assertHTTPFailure(
        statusCode: Int,
        headers: [String: String] = [:],
        expected: InferenceEngineError
    ) async {
        let selectedConnection = connection()
        let engine = OpenAIChatCompletionsEngine(
            connection: selectedConnection,
            credentialStore: EngineCredentialStore(secret: "key"),
            transport: StubOpenAIStreamingTransport([
                .response(statusCode: statusCode, headers: headers)
            ])
        )

        do {
            for try await _ in engine.stream(for: request(selectedConnection)) {}
            XCTFail("Expected HTTP failure for status \(statusCode)")
        } catch {
            XCTAssertEqual(error as? InferenceEngineError, expected)
        }
    }

    func testMapsMissingModelResponseToProviderNeutralError() async {
        await assertHTTPFailure(statusCode: 404, expected: .modelNotFound)
    }

    func testMapsRateLimitAndAcceptsBoundedRetryAfter() async {
        await assertHTTPFailure(
            statusCode: 429,
            headers: ["retry-after": "45"],
            expected: .rateLimited(retryAfter: InferenceRetryAfter(seconds: 45))
        )
    }

    func testRejectsOutOfRangeRateLimitRetryAfterHint() async {
        await assertHTTPFailure(
            statusCode: 429,
            headers: ["retry-after": "301"],
            expected: .rateLimited(retryAfter: nil)
        )
    }

    func testMapsServiceUnavailableAndAcceptsBoundedRetryAfter() async {
        await assertHTTPFailure(
            statusCode: 503,
            headers: ["retry-after": "120"],
            expected: .serviceUnavailable(retryAfter: InferenceRetryAfter(seconds: 120))
        )
    }

    func testUntrustedHTTPErrorDetailsNeverEscapeProviderNeutralMapping() async {
        let selectedConnection = connection()
        let secret = "https://user:secret@example.test/private?token=hidden"
        let providerBody = #"{"error":{"message":"Request failed: \#(secret)","type":"invalid_request_error","code":"invalid_api_key"}}"#
        let transport = StubOpenAIStreamingTransport([
            .response(statusCode: 401, headers: [
                "www-authenticate": "Bearer realm=\"\(secret)\"",
                "location": secret,
                "set-cookie": "session=\(secret)"
            ]),
            .line(providerBody)
        ])
        let engine = OpenAIChatCompletionsEngine(
            connection: selectedConnection,
            credentialStore: EngineCredentialStore(secret: "key"),
            transport: transport
        )

        do {
            for try await _ in engine.stream(for: request(selectedConnection)) {}
            XCTFail("Expected authentication failure")
        } catch {
            XCTAssertEqual(error as? InferenceEngineError, .authenticationRequired)
            XCTAssertFalse(String(describing: error).contains(secret))
        }
    }

    func testOversizedProviderErrorBodyIsDiscardedBeforeClassification() async throws {
        let selectedConnection = connection()
        let secret = "https://user:secret@example.test/private?token=hidden"
        let providerBodyData = try JSONSerialization.data(withJSONObject: [
            "error": [
                "message": String(repeating: "x", count: 66_000) + secret,
                "type": "invalid_request_error",
                "code": "context_length_exceeded"
            ]
        ])
        let providerBody = String(decoding: providerBodyData, as: UTF8.self)
        let engine = OpenAIChatCompletionsEngine(
            connection: selectedConnection,
            credentialStore: EngineCredentialStore(secret: "key"),
            transport: StubOpenAIStreamingTransport([
                .response(statusCode: 400, headers: ["content-type": "application/json"]),
                .line(providerBody)
            ])
        )

        do {
            for try await _ in engine.stream(for: request(selectedConnection)) {}
            XCTFail("Expected an oversized provider error to use the generic mapping")
        } catch {
            XCTAssertEqual(error as? InferenceEngineError, .unsupportedRequest)
            XCTAssertFalse(String(describing: error).contains(secret))
        }
    }

    func testResponseHeaderAllowlistDropsSensitiveAndUnneededMetadata() {
        let secret = "https://user:secret@example.test/private?token=hidden"
        let filtered = OpenAIChatCompletionsEngine.relevantResponseHeaders([
            "Content-Type": "text/event-stream; charset=utf-8",
            "Retry-After": "30",
            "WWW-Authenticate": "Bearer realm=\"\(secret)\"",
            "Location": secret,
            "Set-Cookie": "session=\(secret)"
        ])

        XCTAssertEqual(filtered, [
            "content-type": "text/event-stream; charset=utf-8",
            "retry-after": "30"
        ])
        XCTAssertFalse(filtered.values.contains { $0.contains(secret) })
    }

    func testMapsAuthenticationFailureToProviderNeutralError() async {
        let selectedConnection = connection()
        let transport = StubOpenAIStreamingTransport([
            .response(statusCode: 401, headers: [:])
        ])
        let engine = OpenAIChatCompletionsEngine(
            connection: selectedConnection,
            credentialStore: EngineCredentialStore(secret: "key"),
            transport: transport
        )

        do {
            for try await _ in engine.stream(for: request(selectedConnection)) {}
            XCTFail("Expected authentication failure")
        } catch {
            XCTAssertEqual(error as? InferenceEngineError, .authenticationRequired)
        }
    }

    func testRejectsRequestForDifferentConnection() async {
        let selectedConnection = connection()
        let other = ProviderConnection(name: "Other", provider: .openAI, credentialReference: "other")
        let transport = StubOpenAIStreamingTransport([])
        let engine = OpenAIChatCompletionsEngine(
            connection: selectedConnection,
            credentialStore: EngineCredentialStore(secret: "key"),
            transport: transport
        )

        do {
            for try await _ in engine.stream(for: request(other)) {}
            XCTFail("Expected unsupported request")
        } catch {
            XCTAssertEqual(error as? InferenceEngineError, .unsupportedRequest)
        }
        XCTAssertNil(transport.request())
    }

    func testRejectsNonEventStreamContentType() async {
        let selectedConnection = connection()
        let transport = StubOpenAIStreamingTransport([
            .response(statusCode: 200, headers: ["content-type": "application/json"]),
            .line("data: [DONE]"),
            .line("")
        ])
        let engine = OpenAIChatCompletionsEngine(
            connection: selectedConnection,
            credentialStore: EngineCredentialStore(secret: "key"),
            transport: transport
        )

        do {
            for try await _ in engine.stream(for: request(selectedConnection)) {}
            XCTFail("Expected non-SSE response to be rejected")
        } catch {
            XCTAssertEqual(error as? InferenceEngineError, .invalidResponse)
        }
    }

    func testRejectsMalformedToolCallStream() async {
        let events: [OpenAIStreamingTransportEvent] = [
            .response(statusCode: 200, headers: ["content-type": "text/event-stream"]),
            .line(#"data: {"choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"id":"call_bad","function":{"name":"lookup","arguments":"{"}}]}}]}"#),
            .line(""),
            .line(#"data: {"choices":[{"index":0,"delta":{},"finish_reason":"tool_calls"}]}"#),
            .line("")
        ]
        let selectedConnection = connection()
        let engine = OpenAIChatCompletionsEngine(
            connection: selectedConnection,
            credentialStore: EngineCredentialStore(secret: "key"),
            transport: StubOpenAIStreamingTransport(events)
        )

        do {
            for try await _ in engine.stream(for: request(selectedConnection)) {}
            XCTFail("Expected malformed tool arguments")
        } catch {
            XCTAssertEqual(error as? InferenceEngineError, .invalidResponse)
        }
    }
    func testCancellingEngineStreamTerminatesUnderlyingTransportStream() async {
        let selectedConnection = connection()
        let inferenceRequest = request(selectedConnection)
        let transport = CancellationAwareOpenAIStreamingTransport()
        let engine = OpenAIChatCompletionsEngine(
            connection: selectedConnection,
            credentialStore: EngineCredentialStore(secret: "key"),
            transport: transport
        )

        let consumer = Task {
            defer { transport.consumerFinished.fulfill() }
            do {
                for try await _ in engine.stream(for: inferenceRequest) {}
            } catch {
                // AsyncThrowingStream may finish normally or throw on consumer cancellation.
            }
            if Task.isCancelled {
                transport.consumerCancelled.fulfill()
            }
        }

        await fulfillment(of: [transport.started], timeout: 2)
        consumer.cancel()
        await fulfillment(
            of: [transport.terminated, transport.consumerFinished, transport.consumerCancelled],
            timeout: 2
        )
    }

    private func streamingDelegateHarness() -> (
        AsyncThrowingStream<OpenAIStreamingTransportEvent, Error>,
        URLSession,
        URLSessionDataTask,
        OpenAIStreamingSessionDelegate
    ) {
        let (stream, continuation) = AsyncThrowingStream<OpenAIStreamingTransportEvent, Error>.makeStream()
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        let delegate = OpenAIStreamingSessionDelegate(
            continuation: continuation,
            delegateQueue: queue
        )
        let session = URLSession(configuration: .ephemeral)
        let task = session.dataTask(with: URL(string: "https://example.invalid/chat/completions")!)
        delegate.attach(session: session, task: task)
        return (stream, session, task, delegate)
    }

    private func deliverSuccessfulHTTPResponse(
        session: URLSession,
        task: URLSessionDataTask,
        delegate: OpenAIStreamingSessionDelegate
    ) {
        let response = HTTPURLResponse(
            url: task.originalRequest?.url ?? URL(string: "https://example.invalid")!,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "text/event-stream"]
        )!
        delegate.urlSession(session, dataTask: task, didReceive: response) { _ in }
    }

    func testStreamingDelegateRejectsLineExceeding256KiB() async {
        let (stream, session, task, delegate) = streamingDelegateHarness()
        deliverSuccessfulHTTPResponse(session: session, task: task, delegate: delegate)
        delegate.urlSession(
            session,
            dataTask: task,
            didReceive: Data(repeating: 0x61, count: 256 * 1_024 + 1)
        )

        do {
            for try await _ in stream {}
            XCTFail("Expected an oversized SSE line to be rejected.")
        } catch {
            XCTAssertEqual(error as? InferenceEngineError, .invalidResponse)
        }
    }

    func testStreamingDelegateRejectsResponseExceeding2MiB() async {
        let (stream, session, task, delegate) = streamingDelegateHarness()
        deliverSuccessfulHTTPResponse(session: session, task: task, delegate: delegate)
        delegate.urlSession(
            session,
            dataTask: task,
            didReceive: Data(repeating: 0x61, count: 2 * 1_024 * 1_024 + 1)
        )

        do {
            for try await _ in stream {}
            XCTFail("Expected an oversized provider response to be rejected.")
        } catch {
            XCTAssertEqual(error as? InferenceEngineError, .invalidResponse)
        }
    }

    func testStreamingDelegateRejectsInvalidUTF8Line() async {
        let (stream, session, task, delegate) = streamingDelegateHarness()
        deliverSuccessfulHTTPResponse(session: session, task: task, delegate: delegate)
        delegate.urlSession(session, dataTask: task, didReceive: Data([0xFF, 0x0A]))

        do {
            for try await _ in stream {}
            XCTFail("Expected invalid UTF-8 in an SSE line to be rejected.")
        } catch {
            XCTAssertEqual(error as? InferenceEngineError, .invalidResponse)
        }
    }

    func testStreamingDelegateFramesSSEAcrossNetworkChunks() async throws {
        let (stream, session, task, delegate) = streamingDelegateHarness()
        deliverSuccessfulHTTPResponse(session: session, task: task, delegate: delegate)
        delegate.urlSession(
            session,
            dataTask: task,
            didReceive: Data(#"data: {"choices":[{"index":0,"delta":{"content":"hello""#.utf8)
        )
        var finalChunk = Data("}}]}".utf8)
        finalChunk.append(0x0A)
        delegate.urlSession(session, dataTask: task, didReceive: finalChunk)
        delegate.urlSession(session, task: task, didCompleteWithError: nil)

        var events: [OpenAIStreamingTransportEvent] = []
        for try await event in stream { events.append(event) }
        guard case .response(let statusCode, _) = events.first else {
            return XCTFail("Expected the HTTP response event first.")
        }
        XCTAssertEqual(statusCode, 200)
        guard case .line(let line) = events.dropFirst().first else {
            return XCTFail("Expected one complete SSE line.")
        }
        XCTAssertEqual(line, #"data: {"choices":[{"index":0,"delta":{"content":"hello"}}]}"#)
    }

    private struct LlamaCppTestSettings {
        let baseURL: String
        let modelID: String
        let apiKey: String

        static func fromEnvironment() -> LlamaCppTestSettings? {
            let environment = ProcessInfo.processInfo.environment
            guard let baseURL = environment["LLAMA_CPP_TEST_BASE_URL"],
                  let modelID = environment["LLAMA_CPP_TEST_MODEL"],
                  let apiKey = environment["LLAMA_CPP_TEST_API_KEY"],
                  !baseURL.isEmpty, !modelID.isEmpty, !apiKey.isEmpty else {
                return nil
            }
            return LlamaCppTestSettings(baseURL: baseURL, modelID: modelID, apiKey: apiKey)
        }
    }

    private func llamaCppInferenceRequest(
        connection: ProviderConnection,
        modelID: String
    ) -> InferenceRequest {
        InferenceRequest(
            conversationID: UUID(),
            model: .remote(
                connectionID: connection.id,
                provider: .openAICompatible,
                modelID: modelID
            ),
            messages: [
                InferenceMessage(role: .system, content: "You are a concise assistant. Answer directly."),
                InferenceMessage(role: .user, content: "Reply with one short sentence confirming that the local inference server is working.")
            ],
            configuration: .defaults
        )
    }

    func testLiveLlamaCppOpenAICompatibleStreamingAndUsage() async throws {
        guard let settings = LlamaCppTestSettings.fromEnvironment() else {
            throw XCTSkip("Set LLAMA_CPP_TEST_BASE_URL, LLAMA_CPP_TEST_MODEL and LLAMA_CPP_TEST_API_KEY to run the live llama.cpp integration test.")
        }
        let selectedConnection = ProviderConnection(
            name: "llama.cpp CI provider",
            provider: .openAICompatible,
            baseURL: settings.baseURL,
            credentialReference: "llama-cpp-ci-key"
        )
        let engine = OpenAIChatCompletionsEngine(
            connection: selectedConnection,
            credentialStore: EngineCredentialStore(secret: settings.apiKey)
        )

        var streamedText = ""
        var usage: InferenceUsage?
        var finishReason: InferenceFinishReason?
        for try await event in engine.stream(
            for: llamaCppInferenceRequest(connection: selectedConnection, modelID: settings.modelID)
        ) {
            switch event {
            case .textDelta(let fragment):
                streamedText += fragment
            case .usage(let value):
                usage = value
            case .completed(let reason):
                finishReason = reason
            case .toolCall:
                XCTFail("A text-only integration prompt must not produce a tool call.")
            }
        }

        XCTAssertFalse(streamedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        XCTAssertTrue(finishReason == .stop || finishReason == .length)
        XCTAssertGreaterThan(usage?.inputTokens ?? 0, 0)
        XCTAssertGreaterThan(usage?.outputTokens ?? 0, 0)
    }

    func testLiveLlamaCppOpenAICompatibleRejectsInvalidBearerToken() async throws {
        guard let settings = LlamaCppTestSettings.fromEnvironment() else {
            throw XCTSkip("Set LLAMA_CPP_TEST_BASE_URL, LLAMA_CPP_TEST_MODEL and LLAMA_CPP_TEST_API_KEY to run the live llama.cpp integration test.")
        }
        let selectedConnection = ProviderConnection(
            name: "llama.cpp CI provider",
            provider: .openAICompatible,
            baseURL: settings.baseURL,
            credentialReference: "llama-cpp-invalid-key"
        )
        let engine = OpenAIChatCompletionsEngine(
            connection: selectedConnection,
            credentialStore: EngineCredentialStore(secret: settings.apiKey + "-invalid")
        )

        do {
            for try await _ in engine.stream(
                for: llamaCppInferenceRequest(connection: selectedConnection, modelID: settings.modelID)
            ) {
                XCTFail("The llama.cpp server must reject an invalid bearer token.")
            }
            XCTFail("Expected the live provider to reject invalid authentication.")
        } catch {
            XCTAssertEqual(error as? InferenceEngineError, .authenticationRequired)
        }
    }

}
