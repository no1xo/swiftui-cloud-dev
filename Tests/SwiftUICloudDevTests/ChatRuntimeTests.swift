import XCTest
@testable import SwiftUICloudDev

final class ChatRuntimeTests: XCTestCase {
    func testCompositionRootStreamsAndPersistsDeterministicConversation() async throws {
        let conversationID = UUID()
        let repository = InMemoryConversationRepository()
        let engine = DeterministicInferenceEngine(events: [
            .textDelta("A deterministic "),
            .textDelta("answer."),
            .usage(InferenceUsage(inputTokens: 3, outputTokens: 4)),
            .completed(.stop)
        ])
        let dependencies = AppCompositionRoot.makeDependencies(
            engine: engine,
            conversations: repository,
            resources: FixedResourceMonitor(condition: .nominal)
        )
        let command = validCommand(conversationID: conversationID)

        var received: [ChatEvent] = []
        for try await event in dependencies.sendMessage.send(command) {
            received.append(event)
        }

        XCTAssertEqual(received.count, 4)
        XCTAssertEqual(received[0], .textDelta("A deterministic "))
        XCTAssertEqual(received[1], .textDelta("answer."))
        XCTAssertEqual(received[2], .usage(InferenceUsage(inputTokens: 3, outputTokens: 4)))
        guard case .completed(let completedMessage) = received[3] else {
            return XCTFail("Expected a completed assistant message.")
        }
        XCTAssertEqual(completedMessage.content, "A deterministic answer.")

        let stored = try await repository.conversation(id: conversationID)
        XCTAssertEqual(stored?.messages.map(\.role), [.user, .assistant])
        XCTAssertEqual(stored?.messages.map(\.content), [
            "What is dependency injection?",
            "A deterministic answer."
        ])
    }

    func testRuntimeDoesNotPersistAssistantWhenEngineOmitsCompletion() async throws {
        let conversationID = UUID()
        let repository = InMemoryConversationRepository()
        let dependencies = AppCompositionRoot.makeDependencies(
            engine: DeterministicInferenceEngine(events: [.textDelta("partial")]),
            conversations: repository,
            resources: FixedResourceMonitor(condition: .nominal)
        )

        do {
            for try await _ in dependencies.sendMessage.send(validCommand(conversationID: conversationID)) {}
            XCTFail("Expected an incomplete inference stream to fail.")
        } catch let error as ChatApplicationError {
            XCTAssertEqual(error, .inferenceFailed)
        }

        let stored = try await repository.conversation(id: conversationID)
        XCTAssertEqual(stored?.messages.map(\.role), [.user])
    }

    func testRuntimeRejectsCriticalThermalConditionBeforePersistence() async throws {
        let conversationID = UUID()
        let repository = InMemoryConversationRepository()
        let dependencies = AppCompositionRoot.makeDependencies(
            engine: DeterministicInferenceEngine(events: [.completed(.stop)]),
            conversations: repository,
            resources: FixedResourceMonitor(condition: .critical)
        )

        do {
            for try await _ in dependencies.sendMessage.send(validCommand(conversationID: conversationID)) {}
            XCTFail("Expected critical thermal condition to block inference.")
        } catch let error as ChatApplicationError {
            XCTAssertEqual(error, .resourcesUnavailable)
        }

        let stored = try await repository.conversation(id: conversationID)
        XCTAssertNil(stored)
    }

    func testRuntimeRejectsToolCallsUntilApprovalAndExecutionPipelineExists() async throws {
        let conversationID = UUID()
        let repository = InMemoryConversationRepository()
        let call = ToolCall(
            callID: "call-1",
            name: "external_action",
            arguments: .object([:])
        )
        let dependencies = AppCompositionRoot.makeDependencies(
            engine: DeterministicInferenceEngine(events: [.toolCall(call)]),
            conversations: repository,
            resources: FixedResourceMonitor(condition: .nominal)
        )

        do {
            for try await _ in dependencies.sendMessage.send(validCommand(conversationID: conversationID)) {}
            XCTFail("Unapproved tool calls must not execute.")
        } catch let error as ChatApplicationError {
            XCTAssertEqual(error, .toolExecutionFailed)
        }

        let stored = try await repository.conversation(id: conversationID)
        XCTAssertEqual(stored?.messages.map(\.role), [.user])
    }

    private func validCommand(conversationID: UUID) -> SendMessageCommand {
        SendMessageCommand(
            conversationID: conversationID,
            prompt: "What is dependency injection?",
            model: .remote(
                connectionID: UUID(),
                provider: .openAI,
                modelID: "deterministic-test-model"
            ),
            configuration: .defaults
        )
    }
}

private struct DeterministicInferenceEngine: InferenceEngine {
    let events: [InferenceEvent]
    var identifier: String { "deterministic-test" }

    func stream(for request: InferenceRequest) -> AsyncThrowingStream<InferenceEvent, Error> {
        AsyncThrowingStream { continuation in
            for event in events {
                continuation.yield(event)
            }
            continuation.finish()
        }
    }
}

private struct FixedResourceMonitor: ResourceMonitoring {
    let condition: ResourceThermalCondition

    func snapshot() async -> ResourceSnapshot {
        ResourceSnapshot(
            availableMemoryBytes: 1_000_000_000,
            availableStorageBytes: 10_000_000_000,
            thermalCondition: condition
        )
    }
}

private actor InMemoryConversationRepository: ConversationRepository {
    private var records: [UUID: Conversation] = [:]

    func conversation(id: UUID) async throws -> Conversation? {
        records[id]
    }

    func summaries() async throws -> [ConversationSummary] {
        records.values.map(ConversationSummary.init).sorted {
            $0.updatedAt > $1.updatedAt
        }
    }

    func save(_ conversation: Conversation) async throws {
        records[conversation.id] = conversation
    }

    func deleteConversation(id: UUID) async throws {
        records.removeValue(forKey: id)
    }
}
