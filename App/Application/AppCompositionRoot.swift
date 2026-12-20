import Foundation

/// The single app-owned composition point. Concrete storage and monitoring
/// adapters are injected, while the runtime is assembled here without a DI framework.
enum AppCompositionRoot {
    static func makeDependencies(
        engine: any InferenceEngine,
        conversations: any ConversationRepository,
        resources: any ResourceMonitoring
    ) -> AppDependencies {
        let runtime = ChatRuntime(
            engine: engine,
            conversations: conversations,
            resources: resources
        )
        return AppDependencies(
            sendMessage: runtime,
            conversations: conversations,
            resources: resources
        )
    }
}
