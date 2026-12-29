import Foundation

enum ResourceThermalCondition: String, Sendable {
    case nominal
    case fair
    case serious
    case critical
    case unknown
}

enum ResourceWorkload: Sendable {
    case localInference
    case remoteInference
}

/// Deterministic admission policy for new inference work.
/// Thermal restrictions protect on-device compute without unnecessarily
/// blocking requests executed by a remote provider.
enum ResourceThermalPolicy {
    static func shouldCancelActiveLocalInference(
        condition: ResourceThermalCondition
    ) -> Bool {
        condition == .critical
    }

    static func allowsNewInference(
        workload: ResourceWorkload,
        condition: ResourceThermalCondition
    ) -> Bool {
        switch workload {
        case .remoteInference:
            return true
        case .localInference:
            switch condition {
            case .nominal, .fair:
                return true
            case .serious, .critical, .unknown:
                return false
            }
        }
    }
}

struct ResourceSnapshot: Equatable, Sendable {
    let availableMemoryBytes: UInt64?
    let thermalCondition: ResourceThermalCondition
    let isLowPowerModeEnabled: Bool
    let capturedAt: Date

    init(
        availableMemoryBytes: UInt64?,
        thermalCondition: ResourceThermalCondition = .unknown,
        isLowPowerModeEnabled: Bool = false,
        capturedAt: Date = Date()
    ) {
        self.availableMemoryBytes = availableMemoryBytes
        self.thermalCondition = thermalCondition
        self.isLowPowerModeEnabled = isLowPowerModeEnabled
        self.capturedAt = capturedAt
    }
}

protocol ConversationRepository: Sendable {
    func conversation(id: UUID) async throws -> Conversation?
    func summaries() async throws -> [ConversationSummary]
    func save(_ conversation: Conversation) async throws
    func deleteConversation(id: UUID) async throws
}

protocol ResourceMonitoring: Sendable {
    func snapshot() async -> ResourceSnapshot
    /// When supported, the stream emits the current thermal condition first,
    /// followed by transitions. A finished empty stream means observation is unavailable.
    func thermalStateChanges() -> AsyncStream<ResourceThermalCondition>
}

extension ResourceMonitoring {
    /// Monitors without transition observation provide an immediately finished
    /// stream; the point-in-time snapshot remains authoritative for admission.
    func thermalStateChanges() -> AsyncStream<ResourceThermalCondition> {
        AsyncStream { $0.finish() }
    }
}

struct SendMessageCommand: Equatable, Sendable {
    static let maximumPromptBytes = 1_048_576

    let conversationID: UUID
    let prompt: String
    let model: InferenceModelReference
    let configuration: InferenceConfiguration
    let attachments: [ChatAttachment]
    let modalityCapabilities: ModelModalityCapabilities

    init(
        conversationID: UUID,
        prompt: String,
        model: InferenceModelReference,
        configuration: InferenceConfiguration,
        attachments: [ChatAttachment] = [],
        modalityCapabilities: ModelModalityCapabilities = .unknown
    ) {
        self.conversationID = conversationID
        self.prompt = prompt
        self.model = model
        self.configuration = configuration
        self.attachments = attachments
        self.modalityCapabilities = modalityCapabilities
    }

    var validationError: String? {
        guard (!prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty),
              prompt.utf8.count <= Self.maximumPromptBytes else {
            return "Prompt is empty or exceeds the maximum supported size."
        }
        do {
            try AttachmentCompatibility.validate(attachments, for: modalityCapabilities)
        } catch {
            return error.localizedDescription
        }
        if let error = model.validationError { return error }
        guard configuration.isValid else {
            return configuration.validationError ?? "Inference configuration is invalid."
        }
        return nil
    }
}

enum ChatEvent: Equatable, Sendable {
    case textDelta(String)
    case toolApprovalRequired(ToolCall)
    case usage(InferenceUsage)
    case completed(ConversationMessage)
}

/// Presentation-facing application boundary. Views depend on this protocol,
/// not on provider or inference adapter implementations.
/// Async boundary for user-mediated tool approval. The UI implements this
/// protocol; the application layer depends only on the Sendable contract.
protocol ToolApprovalRequesting: Sendable {
    func requestApproval(for prepared: PreparedToolCall) async -> Bool
}

protocol SendMessageUseCase: Sendable {
    func send(_ command: SendMessageCommand) -> AsyncThrowingStream<ChatEvent, Error>
    func cancel(conversationID: UUID) async
}

struct ChatRuntimePolicy: Equatable, Sendable {
    let requestTimeout: Duration
    let maximumRetryAttempts: Int
    let fallbackRetryDelay: Duration
    let toolExecutionTimeout: Duration

    init(
        requestTimeout: Duration = .seconds(120),
        maximumRetryAttempts: Int = 1,
        fallbackRetryDelay: Duration = .seconds(1),
        toolExecutionTimeout: Duration = .seconds(15)
    ) {
        precondition(requestTimeout > .zero, "Request timeout must be positive.")
        precondition((0...2).contains(maximumRetryAttempts), "Retry attempts must be between zero and two.")
        precondition(fallbackRetryDelay > .zero, "Retry delay must be positive.")
        precondition(toolExecutionTimeout > .zero, "Tool execution timeout must be positive.")
        self.requestTimeout = requestTimeout
        self.maximumRetryAttempts = maximumRetryAttempts
        self.fallbackRetryDelay = fallbackRetryDelay
        self.toolExecutionTimeout = toolExecutionTimeout
    }
}

protocol RuntimeSleeper: Sendable {
    func sleep(for duration: Duration) async throws
}

struct ContinuousRuntimeSleeper: RuntimeSleeper {
    func sleep(for duration: Duration) async throws {
        try await Task.sleep(for: duration)
    }
}

enum ChatApplicationError: Error, Equatable, LocalizedError {
    case invalidCommand(String)
    case conversationNotFound
    case modelUnavailable
    case authenticationRequired
    case rateLimited(retryAfterSeconds: Int?)
    case networkUnavailable
    case providerUnavailable(retryAfterSeconds: Int?)
    case invalidProviderResponse
    case responseTruncated
    case contextWindowExceeded
    case unsupportedInferenceRequest
    case resourcesUnavailable
    case inferenceFailed
    case persistenceFailed
    case toolExecutionFailed
    case toolTimedOut
    case deadlineExceeded
    case requestAlreadyRunning

    var errorDescription: String? {
        switch self {
        case .invalidCommand(let message): return message
        case .conversationNotFound: return "Konuşma bulunamadı."
        case .modelUnavailable: return "Seçilen model sağlayıcıda bulunamadı."
        case .authenticationRequired: return "Sağlayıcı kimlik doğrulaması başarısız. API anahtarını kontrol edin."
        case .rateLimited(let seconds):
            return seconds.map { "Sağlayıcı hız sınırı uyguladı. (\($0)) saniye sonra yeniden deneyin." }
                ?? "Sağlayıcı hız sınırı uyguladı. Daha sonra yeniden deneyin."
        case .networkUnavailable: return "Ağ bağlantısı kurulamadı."
        case .providerUnavailable: return "Yapay zekâ sağlayıcısı şu anda kullanılamıyor."
        case .invalidProviderResponse: return "Sağlayıcı geçersiz veya okunamayan bir yanıt döndürdü."
        case .responseTruncated: return "Sağlayıcı yanıtı tamamlamadan kesti. Kısmi yanıt tamamlanmış kabul edilmedi."
        case .contextWindowExceeded:
            return "Bu konuşma seçilen modelin bağlam penceresini aşıyor. Geçmiş silinmedi veya kısaltılmadı; daha geniş bağlam destekleyen bir model seçin."
        case .unsupportedInferenceRequest:
            return "Sağlayıcı isteği kabul etmedi. Modelin bağlam sınırı, model adı ve desteklenen parametreleri kontrol edin."
        case .resourcesUnavailable: return "Bu istek için cihaz kaynakları yetersiz."
        case .inferenceFailed: return "Çıkarım isteği tamamlanamadı."
        case .persistenceFailed: return "Konuşma geçmişi kaydedilemedi."
        case .toolExecutionFailed: return "Araç çağrısı tamamlanamadı."
        case .toolTimedOut: return "Araç zaman aşımına uğradı; uzak işlem tamamlanmış olabilir. Tekrar etmeden önce sonucu doğrulayın."
        case .deadlineExceeded: return "İstek zaman aşımına uğradı."
        case .requestAlreadyRunning: return "Bu konuşma için başka bir istek zaten çalışıyor."
        }
    }
}

/// Immutable dependency bundle for initializer-based composition.
/// Concrete adapters are supplied by the app composition root.
struct AppDependencies: Sendable {
    let sendMessage: any SendMessageUseCase
    let conversations: any ConversationRepository
    let resources: any ResourceMonitoring

    init(
        sendMessage: any SendMessageUseCase,
        conversations: any ConversationRepository,
        resources: any ResourceMonitoring
    ) {
        self.sendMessage = sendMessage
        self.conversations = conversations
        self.resources = resources
    }
}
