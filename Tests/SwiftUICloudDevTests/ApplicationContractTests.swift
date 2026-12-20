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
