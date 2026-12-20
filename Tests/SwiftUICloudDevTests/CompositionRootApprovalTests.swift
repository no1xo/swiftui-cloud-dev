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
}
