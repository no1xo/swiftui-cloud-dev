import Foundation

enum AIProvider: String, CaseIterable, Codable, Hashable, Sendable {
    case openAI
    case gemini
    case claude
    case openAICompatible
    case local

    var displayName: String {
        switch self {
        case .openAI: return "OpenAI"
        case .gemini: return "Google Gemini"
        case .claude: return "Anthropic Claude"
        case .openAICompatible: return "OpenAI-compatible"
        case .local: return "Local"
        }
    }

    var defaultBaseURL: String? {
        switch self {
        case .openAI: return "https://api.openai.com/v1"
        case .gemini: return "https://generativelanguage.googleapis.com/v1beta"
        case .claude: return "https://api.anthropic.com/v1"
        case .openAICompatible, .local: return nil
        }
    }

    var defaultAuthentication: ProviderAuthentication {
        switch self {
        case .openAI, .openAICompatible: return .bearerToken
        case .gemini: return .googleAPIKey
        case .claude: return .apiKeyHeader
        case .local: return .none
        }
    }
}

enum ProviderAuthentication: String, Codable, Sendable {
    case bearerToken
    case apiKeyHeader
    case googleAPIKey
    case none
}

enum ModelAPIProtocol: String, CaseIterable, Codable, Sendable {
    case openAIChatCompletions
    case openAIResponses
    case anthropicMessages
    case geminiGenerateContent
    case localInference
}

struct ProviderConnection: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var name: String
    var provider: AIProvider
    var baseURL: String?
    /// Keychain lookup key only. The credential itself must never be stored here.
    var credentialReference: String?
    var authentication: ProviderAuthentication
    var isEnabled: Bool

    init(
        id: UUID = UUID(),
        name: String,
        provider: AIProvider,
        baseURL: String? = nil,
        credentialReference: String? = nil,
        authentication: ProviderAuthentication? = nil,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.provider = provider
        self.baseURL = baseURL ?? provider.defaultBaseURL
        self.credentialReference = credentialReference
        self.authentication = authentication ?? provider.defaultAuthentication
        self.isEnabled = isEnabled
    }

    /// The network origin shown to users before cloud transmission.
    /// The path is intentionally omitted because custom endpoints may encode
    /// sensitive routing data in it.
    var endpointOrigin: String {
        guard let value = baseURL ?? provider.defaultBaseURL,
              let components = URLComponents(string: value),
              let scheme = components.scheme,
              let host = components.host else {
            return provider.displayName
        }
        let normalizedHost: String
        if host.hasPrefix("[") && host.hasSuffix("]") {
            normalizedHost = host.lowercased()
        } else if host.contains(":") {
            normalizedHost = "[\(host.lowercased())]"
        } else {
            normalizedHost = host.lowercased()
        }
        let port = components.port.map { ":\($0)" } ?? ""
        return "\(scheme.lowercased())://\(normalizedHost)\(port)"
    }

    var isReadyForRequests: Bool {
        guard isEnabled else { return false }
        if provider == .local { return true }
        guard let credentialReference, !credentialReference.isEmpty else { return false }
        return validationError == nil
    }

    var validationError: String? {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return "Connection name cannot be empty."
        }
        if provider == .local { return nil }
        guard let baseURL,
              !baseURL.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
              let components = URLComponents(string: baseURL),
              let scheme = components.scheme?.lowercased(),
              let host = components.host, !host.isEmpty else {
            return "A valid base URL is required."
        }
        let normalizedHost = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]")).lowercased()
        let isLoopback = normalizedHost == "localhost" || normalizedHost == "127.0.0.1" || normalizedHost == "::1"
        guard scheme == "https" || (scheme == "http" && isLoopback) else {
            return "Remote providers require HTTPS. HTTP is allowed only for loopback hosts."
        }
        if let port = components.port, !(1...65_535).contains(port) {
            return "Base URL port must be between 1 and 65535."
        }
        guard components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil else {
            return "Base URL must not contain credentials, query parameters, or fragments."
        }
        return nil
    }
}

struct ModelEndpoint: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var connectionID: UUID
    var modelID: String
    var displayName: String
    var apiProtocol: ModelAPIProtocol
    var contextWindow: Int?
    var supportsStreaming: Bool
    var supportsTools: Bool
    var supportsVision: Bool
    var modalityCapabilities: ModelModalityCapabilities

    init(
        id: UUID = UUID(),
        connectionID: UUID,
        modelID: String,
        displayName: String,
        apiProtocol: ModelAPIProtocol,
        contextWindow: Int? = nil,
        supportsStreaming: Bool = false,
        supportsTools: Bool = false,
        supportsVision: Bool = false,
        modalityCapabilities: ModelModalityCapabilities = .unknown
    ) {
        self.id = id
        self.connectionID = connectionID
        self.modelID = modelID
        self.displayName = displayName
        self.apiProtocol = apiProtocol
        self.contextWindow = contextWindow
        self.supportsStreaming = supportsStreaming
        self.supportsTools = supportsTools
        self.supportsVision = supportsVision
        self.modalityCapabilities = modalityCapabilities
    }

    var validationError: String? {
        guard !modelID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return "Model ID cannot be empty."
        }
        guard !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return "Model display name cannot be empty."
        }
        if let contextWindow, contextWindow <= 0 {
            return "Context window must be greater than zero."
        }
        return nil
    }

    /// Legacy catalog booleans are positive evidence only when true.
    /// A false value remains unknown until the provider explicitly denies support.
    var inferenceCapabilities: InferenceCapabilities {
        let vision: ModelCapabilityStatus
        if supportsVision {
            vision = .supported
        } else {
            switch modalityCapabilities.images {
            case .supported: vision = .supported
            case .unsupported: vision = .unsupported
            case .unknown: vision = .unknown
            }
        }
        return InferenceCapabilities(
            streaming: supportsStreaming ? .supported : .unknown,
            toolCalling: supportsTools ? .supported : .unknown,
            vision: vision,
            contextWindowTokens: contextWindow
        )
    }
}

enum RoutingStrategy: String, Codable, Sendable {
    case manual
    case cheapest
    case preferred
    case fallback
}

struct RoutingPolicy: Codable, Equatable, Sendable {
    var strategy: RoutingStrategy
    var preferredEndpointID: UUID?
    var fallbackEndpointIDs: [UUID]

    static let manual = RoutingPolicy(
        strategy: .manual,
        preferredEndpointID: nil,
        fallbackEndpointIDs: []
    )

    var validationError: String? {
        if strategy == .preferred && preferredEndpointID == nil {
            return "Preferred routing requires a preferred model endpoint."
        }
        if strategy == .fallback && fallbackEndpointIDs.isEmpty {
            return "Fallback routing requires at least one fallback model endpoint."
        }
        if Set(fallbackEndpointIDs).count != fallbackEndpointIDs.count {
            return "Fallback model endpoints must be unique."
        }
        return nil
    }
}

enum UsageCostSource: String, Codable, Sendable {
    case providerReported
    case locallyEstimated
    case unavailable
}

struct PricingProfile: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var endpointID: UUID
    var inputUSDPerMillionTokens: Double
    var outputUSDPerMillionTokens: Double
    var cacheReadUSDPerMillionTokens: Double?

    init(
        id: UUID = UUID(),
        endpointID: UUID,
        inputUSDPerMillionTokens: Double,
        outputUSDPerMillionTokens: Double,
        cacheReadUSDPerMillionTokens: Double? = nil
    ) {
        self.id = id
        self.endpointID = endpointID
        self.inputUSDPerMillionTokens = inputUSDPerMillionTokens
        self.outputUSDPerMillionTokens = outputUSDPerMillionTokens
        self.cacheReadUSDPerMillionTokens = cacheReadUSDPerMillionTokens
    }

    var isValid: Bool {
        let prices = [inputUSDPerMillionTokens, outputUSDPerMillionTokens]
            + (cacheReadUSDPerMillionTokens.map { [$0] } ?? [])
        return prices.allSatisfy { $0.isFinite && $0 >= 0 }
    }
}

struct UsageRecord: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var connectionID: UUID
    var endpointID: UUID
    var inputTokens: Int
    var outputTokens: Int
    var cacheReadTokens: Int
    var durationMilliseconds: Int?
    var estimatedCostUSD: Double?
    var costSource: UsageCostSource
    var recordedAt: Date

    init(
        id: UUID = UUID(),
        connectionID: UUID,
        endpointID: UUID,
        inputTokens: Int,
        outputTokens: Int,
        cacheReadTokens: Int = 0,
        durationMilliseconds: Int? = nil,
        estimatedCostUSD: Double? = nil,
        costSource: UsageCostSource = .unavailable,
        recordedAt: Date = Date()
    ) {
        self.id = id
        self.connectionID = connectionID
        self.endpointID = endpointID
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheReadTokens = cacheReadTokens
        self.durationMilliseconds = durationMilliseconds
        self.estimatedCostUSD = estimatedCostUSD
        self.costSource = costSource
        self.recordedAt = recordedAt
    }

    var isValid: Bool {
        inputTokens >= 0 && outputTokens >= 0 && cacheReadTokens >= 0
            && (durationMilliseconds.map { $0 >= 0 } ?? true)
            && (estimatedCostUSD.map { $0.isFinite && $0 >= 0 } ?? true)
    }
}
