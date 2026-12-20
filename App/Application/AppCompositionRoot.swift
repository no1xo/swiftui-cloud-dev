import Foundation

/// The single app-owned composition point. Concrete storage and monitoring
/// adapters are injected, while the runtime is assembled here without a DI framework.
enum AppCompositionRoot {
    @MainActor
    static func makeDependencies(
        engine: any InferenceEngine,
        conversations: any ConversationRepository,
        resources: any ResourceMonitoring,
        registeredTools: [ToolDefinition] = [],
        toolUseEnabled: Bool = false,
        toolExecutor: (any ToolExecuting)? = nil,
        approvalCoordinator: ToolApprovalCoordinator? = nil,
        requestApproval: @escaping @Sendable (PreparedToolCall) async -> Bool = { _ in false }
    ) -> AppDependencies {
        let approvalHandler: @Sendable (PreparedToolCall) async -> Bool
        if let approvalCoordinator {
            approvalHandler = { prepared in
                await approvalCoordinator.requestApproval(for: prepared)
            }
        } else {
            approvalHandler = requestApproval
        }

        let runtime = ChatRuntime(
            engine: engine,
            conversations: conversations,
            resources: resources,
            registeredTools: registeredTools,
            toolUseEnabled: toolUseEnabled,
            toolExecutor: toolExecutor,
            requestApproval: approvalHandler
        )
        return AppDependencies(
            sendMessage: runtime,
            conversations: conversations,
            resources: resources
        )
    }
}
