import Foundation

/// The single app-owned composition point. Concrete storage and monitoring
/// adapters are injected, while the runtime is assembled here without a DI framework.
enum AppCompositionRoot {
    static func makeDependencies(
        engine: any InferenceEngine,
        conversations: any ConversationRepository,
        resources: any ResourceMonitoring,
        registeredTools: [ToolDefinition] = [],
        toolUseEnabled: Bool = false,
        toolExecutor: (any ToolExecuting)? = nil,
        requestApproval: @escaping @Sendable (PreparedToolCall) async -> Bool = { _ in false }
    ) -> AppDependencies {
        let runtime = ChatRuntime(
            engine: engine,
            conversations: conversations,
            resources: resources,
            registeredTools: registeredTools,
            toolUseEnabled: toolUseEnabled,
            toolExecutor: toolExecutor,
            requestApproval: requestApproval
        )
        return AppDependencies(
            sendMessage: runtime,
            conversations: conversations,
            resources: resources
        )
    }
}
