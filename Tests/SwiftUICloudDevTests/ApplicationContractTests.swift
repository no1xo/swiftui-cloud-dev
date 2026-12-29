import XCTest
@testable import SwiftUICloudDev

final class ApplicationContractTests: XCTestCase {
    func testConversationAppendUpdatesMessageCountAndTimestamp() {
        let start = Date(timeIntervalSince1970: 1_000)
        var conversation = Conversation(title: "Contract test", createdAt: start)
        let messageDate = Date(timeIntervalSince1970: 1_100)
        conversation.append(
            ConversationMessage(role: .user, content: "Hello", createdAt: messageDate)
        )

        XCTAssertEqual(conversation.messages.count, 1)
        XCTAssertEqual(conversation.updatedAt, messageDate)
        XCTAssertNil(conversation.validationError)
        XCTAssertEqual(ConversationSummary(conversation).messageCount, 1)
    }

    func testConversationRejectsDuplicateMessageIdentifiers() {
        let messageID = UUID()
        let first = ConversationMessage(id: messageID, role: .user, content: "First")
        let second = ConversationMessage(id: messageID, role: .assistant, content: "Second")
        let conversation = Conversation(messages: [first, second])

        XCTAssertEqual(
            conversation.validationError,
            "Conversation message identifiers must be unique."
        )
    }

    func testSessionRequiresRequestWhileRunning() {
        let session = ConversationSession(conversationID: UUID(), state: .running)

        XCTAssertEqual(
            session.validationError,
            "An active session state requires an active request identifier."
        )
    }

    func testSessionRejectsRequestWhenIdle() {
        let session = ConversationSession(
            conversationID: UUID(),
            state: .idle,
            activeRequestID: UUID()
        )

        XCTAssertEqual(
            session.validationError,
            "An inactive session state cannot retain an active request identifier."
        )
    }

    func testSendMessageCommandRejectsWhitespaceOnlyPrompt() {
        let command = SendMessageCommand(
            conversationID: UUID(),
            prompt: "  \n ",
            model: .remote(
                connectionID: UUID(),
                provider: .openAI,
                modelID: "gpt-test"
            ),
            configuration: .defaults
        )

        XCTAssertNotNil(command.validationError)
    }

    func testSendMessageCommandAcceptsValidRemoteRequest() {
        let command = SendMessageCommand(
            conversationID: UUID(),
            prompt: "Explain protocol-oriented design.",
            model: .remote(
                connectionID: UUID(),
                provider: .openAI,
                modelID: "gpt-test"
            ),
            configuration: .defaults
        )

        XCTAssertNil(command.validationError)
    }

    func testInferenceRequestRejectsToolMessageWithoutCallIdentifier() {
        let request = InferenceRequest(
            conversationID: UUID(),
            model: .remote(
                connectionID: UUID(),
                provider: .openAI,
                modelID: "gpt-test"
            ),
            messages: [InferenceMessage(role: .tool, content: "Result")],
            configuration: .defaults
        )

        XCTAssertEqual(
            request.validationError,
            "Tool messages require a valid tool call identifier."
        )
    }

    func testInferenceUsageRejectsNegativeTokenCounts() {
        XCTAssertFalse(InferenceUsage(inputTokens: -1).isValid)
        XCTAssertTrue(InferenceUsage(inputTokens: 10, outputTokens: 5).isValid)
    }

    func testLocalModelDescriptorRejectsNegativeSize() {
        let model = ModelDescriptor(
            displayName: "Test model",
            format: .gguf,
            localPath: "/models/test.gguf",
            sizeInBytes: -1
        )

        XCTAssertEqual(model.validationError, "Model size cannot be negative.")
        XCTAssertNotNil(InferenceModelReference.local(model).validationError)
    }

    func testLocalModelDescriptorRejectsEmptyPath() {
        let model = ModelDescriptor(
            displayName: "Test model",
            format: .mlx,
            localPath: "  "
        )

        XCTAssertEqual(model.validationError, "Local model path is empty or too long.")
    }

    func testLocalModelDescriptorAcceptsValidMetadata() {
        let model = ModelDescriptor(
            displayName: "Test model",
            format: .gguf,
            localPath: "/models/test.gguf",
            sizeInBytes: 1_024
        )

        XCTAssertNil(model.validationError)
        XCTAssertNil(InferenceModelReference.local(model).validationError)
    }

    func testConversationCodableRoundTripPreservesMessages() throws {
        let timestamp = Date(timeIntervalSince1970: 1_700_000_000)
        let message = ConversationMessage(
            role: .assistant,
            content: "Persisted response",
            createdAt: timestamp
        )
        let conversation = Conversation(
            title: "Serialization",
            createdAt: timestamp,
            messages: [message]
        )

        let data = try JSONEncoder().encode(conversation)
        let decoded = try JSONDecoder().decode(Conversation.self, from: data)

        XCTAssertEqual(decoded, conversation)
        XCTAssertNil(decoded.validationError)
    }

    func testUnknownCapabilitiesAreNotTreatedAsSupported() {
        let capabilities = InferenceCapabilities.unknown

        XCTAssertEqual(capabilities.streaming, .unknown)
        XCTAssertEqual(capabilities.toolCalling, .unknown)
        XCTAssertEqual(capabilities.vision, .unknown)
        XCTAssertEqual(capabilities.cancellation, .unknown)
        XCTAssertFalse(capabilities.toolCalling.isSupported)
    }

    func testModelEndpointMapsPositiveEvidenceWithoutInferringUnsupported() {
        let endpoint = ModelEndpoint(
            connectionID: UUID(),
            modelID: "catalog-model",
            displayName: "Catalog model",
            apiProtocol: .openAIChatCompletions,
            supportsStreaming: true,
            supportsTools: false,
            supportsVision: false
        )

        XCTAssertEqual(endpoint.inferenceCapabilities.streaming, .supported)
        XCTAssertEqual(endpoint.inferenceCapabilities.toolCalling, .unknown)
        XCTAssertEqual(endpoint.inferenceCapabilities.vision, .unknown)
    }

    func testInferenceCapabilitiesRejectInvalidContextWindow() {
        let capabilities = InferenceCapabilities(contextWindowTokens: 0)

        XCTAssertEqual(
            capabilities.validationError,
            "Context window must be greater than zero."
        )
    }

    func testMockInferenceEngineDrivesTypedStreamingContract() async throws {
        let expected: [InferenceEvent] = [
            .textDelta("Hello"),
            .usage(InferenceUsage(inputTokens: 4, outputTokens: 1)),
            .completed(.stop)
        ]
        let engine = MockInferenceEngine(events: expected)
        let request = InferenceRequest(
            conversationID: UUID(),
            model: .remote(
                connectionID: UUID(),
                provider: .openAI,
                modelID: "gpt-test"
            ),
            messages: [InferenceMessage(role: .user, content: "Hi")],
            configuration: .defaults
        )

        var received: [InferenceEvent] = []
        for try await event in engine.stream(for: request) {
            received.append(event)
        }

        XCTAssertEqual(engine.identifier, "mock")
        XCTAssertEqual(received, expected)
    }
}

private struct MockInferenceEngine: InferenceEngine {
    let events: [InferenceEvent]
    var identifier: String { "mock" }

    func stream(for request: InferenceRequest) -> AsyncThrowingStream<InferenceEvent, Error> {
        AsyncThrowingStream { continuation in
            for event in events {
                continuation.yield(event)
            }
            continuation.finish()
        }
    }
}
