import Foundation

enum AppCompositionRootError: Error, Equatable {
    case connectionNotReady
    case unsupportedProvider
    case unsupportedModelProtocol
    case unsupportedModelCapability
    case modelConnectionMismatch
}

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
        approvalCoordinator: (any ToolApprovalRequesting)? = nil,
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

    /// Creates the production OpenAI Chat Completions path for one explicitly
    /// selected connection and model. Other provider protocols fail closed.
    static func makeOpenAIChatDependencies(
        connection: ProviderConnection,
        model: ModelEndpoint,
        credentialStore: any CredentialStoring,
        conversations: any ConversationRepository,
        resources: any ResourceMonitoring,
        transport: any OpenAIStreamingTransport = URLSessionOpenAIStreamingTransport(),
        approvalCoordinator: (any ToolApprovalRequesting)? = nil,
        toolCallingApproved: Bool = false,
        webSearchConfiguration: WebSearchConfiguration? = nil,
        webSearchToolExecutor: (any ToolExecuting)? = nil
    ) throws -> AppDependencies {
        guard model.connectionID == connection.id else {
            throw AppCompositionRootError.modelConnectionMismatch
        }
        guard model.apiProtocol == .openAIChatCompletions else {
            throw AppCompositionRootError.unsupportedModelProtocol
        }
        guard model.inferenceCapabilities.streaming.isSupported else {
            throw AppCompositionRootError.unsupportedModelCapability
        }
        guard connection.provider == .openAI || connection.provider == .openAICompatible else {
            throw AppCompositionRootError.unsupportedProvider
        }
        guard connection.isReadyForRequests,
              connection.authentication == .bearerToken else {
            throw AppCompositionRootError.connectionNotReady
        }

        let engine = OpenAIChatCompletionsEngine(
            connection: connection,
            credentialStore: credentialStore,
            transport: transport
        )
        // Tool calling is enabled only when the selected model has positive
        // capability evidence and the user explicitly supplied a search configuration.
        let webSearchEnabled = toolCallingApproved
            && webSearchConfiguration != nil
            && model.inferenceCapabilities.toolCalling.isSupported
            && webSearchToolExecutor != nil
        let registeredTools = webSearchEnabled ? [WebSearchToolContract.definition] : []

        return makeDependencies(
            engine: engine,
            conversations: conversations,
            resources: resources,
            registeredTools: registeredTools,
            toolUseEnabled: webSearchEnabled,
            toolExecutor: webSearchEnabled ? webSearchToolExecutor : nil,
            approvalCoordinator: approvalCoordinator
        )
    }
}
