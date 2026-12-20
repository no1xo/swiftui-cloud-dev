import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import SwiftUICloudDevCore

private actor ApprovalProbe: ToolApprovalRequesting {
    private let decision: Bool
    private var received: [PreparedToolCall] = []

    init(decision: Bool) { self.decision = decision }

    func requestApproval(for prepared: PreparedToolCall) async -> Bool {
        received.append(prepared)
        return decision
    }

    func requests() -> [PreparedToolCall] { received }
}

private actor CompositionToolExecutor: ToolExecuting {
    private var executed: [ToolCall] = []

    func execute(_ call: ToolCall) async throws -> ToolResult {
        executed.append(call)
        return ToolResult(callID: call.callID, content: "executed", isError: false)
    }

    func calls() -> [ToolCall] { executed }
}

private final class CompositionInferenceEngine: InferenceEngine, @unchecked Sendable {
    private let call: ToolCall

    init(call: ToolCall) { self.call = call }

    var identifier: String { "composition-approval-test" }

    func stream(for request: InferenceRequest) -> AsyncThrowingStream<InferenceEvent, Error> {
        AsyncThrowingStream { continuation in
            if request.messages.last?.role == .tool {
                continuation.yield(.textDelta("finished"))
                continuation.yield(.completed(.stop))
            } else {
                continuation.yield(.toolCall(call))
                continuation.yield(.completed(.toolCalls))
            }
            continuation.finish()
        }
    }
}

private actor CompositionConversationStore: ConversationRepository {
    private var values: [UUID: Conversation] = [:]

    func conversation(id: UUID) async throws -> Conversation? { values[id] }
    func summaries() async throws -> [ConversationSummary] {
        values.values.map(ConversationSummary.init)
    }
    func save(_ conversation: Conversation) async throws { values[conversation.id] = conversation }
    func deleteConversation(id: UUID) async throws { values.removeValue(forKey: id) }
}

private struct CompositionResourceMonitor: ResourceMonitoring {
    func snapshot() async -> ResourceSnapshot {
        ResourceSnapshot(
            availableMemoryBytes: 1_000_000_000,
            availableStorageBytes: 1_000_000_000,
            thermalCondition: .nominal
        )
    }
}


private struct FactoryCredentialStore: CredentialStoring {
    func save(_ credential: String, reference: String) throws -> String { reference }
    func read(reference: String) throws -> String { "test-secret" }
    func delete(reference: String) throws {}
}

private struct FactoryOpenAITransport: OpenAIStreamingTransport {
    func events(for request: URLRequest) -> AsyncThrowingStream<OpenAIStreamingTransportEvent, Error> {
        AsyncThrowingStream { continuation in
            continuation.yield(.response(statusCode: 200, headers: [:]))
            continuation.yield(.line(#"data: {"choices":[{"index":0,"delta":{},"finish_reason":"stop"}]}"#))
            continuation.yield(.line(""))
            continuation.yield(.line("data: [DONE]"))
            continuation.yield(.line(""))
            continuation.finish()
        }
    }
}

final class CompositionRootApprovalTests: XCTestCase {
    private func toolDefinition() -> ToolDefinition {
        ToolDefinition(
            name: "mutate_record",
            description: "Mutate one record.",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "value": .object(["type": .string("string")])
                ]),
                "required": .array([.string("value")]),
                "additionalProperties": .bool(false)
            ]),
            capability: .externalSideEffect
        )
    }

    private func toolCall() -> ToolCall {
        ToolCall(
            callID: "composition-call-1",
            name: "mutate_record",
            arguments: .object(["value": .string("sample")])
        )
    }

    private func makeCommand() -> SendMessageCommand {
        SendMessageCommand(
            conversationID: UUID(),
            prompt: "Perform the operation.",
            model: .remote(connectionID: UUID(), provider: .openAI, modelID: "test-model"),
            configuration: .defaults
        )
    }

    func testCompositionRootRoutesApprovalToInjectedCoordinatorAndExecutesOnGrant() async throws {
        let call = toolCall()
        let approval = ApprovalProbe(decision: true)
        let executor = CompositionToolExecutor()
        let dependencies = AppCompositionRoot.makeDependencies(
            engine: CompositionInferenceEngine(call: call),
            conversations: CompositionConversationStore(),
            resources: CompositionResourceMonitor(),
            registeredTools: [toolDefinition()],
            toolUseEnabled: true,
            toolExecutor: executor,
            approvalCoordinator: approval
        )

        for try await _ in dependencies.sendMessage.send(makeCommand()) {}

        let received = await approval.requests()
        let executed = await executor.calls()
        XCTAssertEqual(received.map(\.call), [call])
        XCTAssertEqual(received.map(\.approvalRequirement), [.userConfirmation])
        XCTAssertEqual(executed, [call])
    }

    func testCompositionRootFailsClosedWhenInjectedCoordinatorDenies() async throws {
        let call = toolCall()
        let approval = ApprovalProbe(decision: false)
        let executor = CompositionToolExecutor()
        let dependencies = AppCompositionRoot.makeDependencies(
            engine: CompositionInferenceEngine(call: call),
            conversations: CompositionConversationStore(),
            resources: CompositionResourceMonitor(),
            registeredTools: [toolDefinition()],
            toolUseEnabled: true,
            toolExecutor: executor,
            approvalCoordinator: approval
        )

        for try await _ in dependencies.sendMessage.send(makeCommand()) {}

        let received = await approval.requests()
        let executed = await executor.calls()
        XCTAssertEqual(received.map(\.call), [call])
        XCTAssertTrue(executed.isEmpty)
    }
    func testProductionFactoryBuildsSelectedOpenAIEngineIntoChatRuntime() async throws {
        let connection = ProviderConnection(
            name: "Production test",
            provider: .openAI,
            credentialReference: "factory-key"
        )
        let model = ModelEndpoint(
            connectionID: connection.id,
            modelID: "gpt-test",
            displayName: "GPT Test",
            apiProtocol: .openAIChatCompletions,
            supportsStreaming: true
        )
        let dependencies = try AppCompositionRoot.makeOpenAIChatDependencies(
            connection: connection,
            model: model,
            credentialStore: FactoryCredentialStore(),
            conversations: CompositionConversationStore(),
            resources: CompositionResourceMonitor(),
            transport: FactoryOpenAITransport()
        )
        let conversationID = UUID()
        let command = SendMessageCommand(
            conversationID: conversationID,
            prompt: "Hello",
            model: .remote(connectionID: connection.id, provider: .openAI, modelID: model.modelID),
            configuration: .defaults
        )

        var completedMessage: ConversationMessage?
        for try await event in dependencies.sendMessage.send(command) {
            if case .completed(let message) = event {
                completedMessage = message
            }
        }

        XCTAssertEqual(completedMessage?.role, .assistant)
        XCTAssertEqual(completedMessage?.content, "")
    }

    func testProductionFactoryRejectsModelFromAnotherConnection() {
        let connection = ProviderConnection(
            name: "Production test",
            provider: .openAI,
            credentialReference: "factory-key"
        )
        let model = ModelEndpoint(
            connectionID: UUID(),
            modelID: "gpt-test",
            displayName: "GPT Test",
            apiProtocol: .openAIChatCompletions
        )

        XCTAssertThrowsError(try AppCompositionRoot.makeOpenAIChatDependencies(
            connection: connection,
            model: model,
            credentialStore: FactoryCredentialStore(),
            conversations: CompositionConversationStore(),
            resources: CompositionResourceMonitor(),
            transport: FactoryOpenAITransport()
        )) { error in
            XCTAssertEqual(error as? AppCompositionRootError, .modelConnectionMismatch)
        }
    }

}
