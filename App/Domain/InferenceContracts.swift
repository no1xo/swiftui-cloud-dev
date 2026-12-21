import Foundation

enum InferenceModelReference: Equatable, Sendable {
    case local(ModelDescriptor)
    case remote(connectionID: UUID, provider: AIProvider, modelID: String)

    var validationError: String? {
        switch self {
        case .local(let model):
            if let error = model.validationError { return error }
        case .remote(_, let provider, let modelID):
            guard provider != .local else {
                return "A remote model reference cannot use the local provider."
            }
            guard !modelID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  modelID.utf8.count <= 256 else {
                return "Remote model identifier is invalid."
            }
        }
        return nil
    }
}

struct InferenceMessage: Equatable, Sendable {
    let role: ConversationMessageRole
    let content: String
    let toolCallID: String?
    let toolCalls: [ToolCall]
    let attachments: [ChatAttachment]

    init(
        role: ConversationMessageRole,
        content: String,
        toolCallID: String? = nil,
        toolCalls: [ToolCall] = [],
        attachments: [ChatAttachment] = []
    ) {
        self.role = role
        self.content = content
        self.toolCallID = toolCallID
        self.toolCalls = toolCalls
        self.attachments = attachments
    }

    var validationError: String? {
        guard content.utf8.count <= ConversationMessage.maximumContentBytes else {
            return "Inference message exceeds the maximum supported size."
        }
        do {
            try AttachmentCompatibility.validatePayloads(attachments)
        } catch {
            return error.localizedDescription
        }
        if role == .tool {
            guard let toolCallID, !toolCallID.isEmpty, toolCallID.utf8.count <= 256 else {
                return "Tool messages require a valid tool call identifier."
            }
        } else if toolCallID != nil {
            return "Only tool messages may contain a tool call identifier."
        }
        if !toolCalls.isEmpty {
            guard role == .assistant, toolCallID == nil,
                  toolCalls.count <= ToolCallGate.maximumCallsPerResponse,
                  Set(toolCalls.map(\.callID)).count == toolCalls.count,
                  toolCalls.allSatisfy({ !$0.callID.isEmpty && $0.callID.utf8.count <= ToolCallGate.maximumCallIDBytes }) else {
                return "Only assistant messages may contain a bounded, uniquely identified tool-call batch."
            }
        }
        return nil
    }
}

struct InferenceRequest: Equatable, Sendable {
    static let maximumTools = 64

    let id: UUID
    let conversationID: UUID
    let model: InferenceModelReference
    let messages: [InferenceMessage]
    let configuration: InferenceConfiguration
    let tools: [ToolDefinition]
    let modalityCapabilities: ModelModalityCapabilities

    init(
        id: UUID = UUID(),
        conversationID: UUID,
        model: InferenceModelReference,
        messages: [InferenceMessage],
        configuration: InferenceConfiguration,
        tools: [ToolDefinition] = [],
        modalityCapabilities: ModelModalityCapabilities = .unknown
    ) {
        self.id = id
        self.conversationID = conversationID
        self.model = model
        self.messages = messages
        self.configuration = configuration
        self.tools = tools
        self.modalityCapabilities = modalityCapabilities
    }

    var validationError: String? {
        if let error = model.validationError { return error }
        guard configuration.isValid else {
            return configuration.validationError ?? "Inference configuration is invalid."
        }
        guard !messages.isEmpty else {
            return "Inference request must contain at least one message."
        }
        if let invalidMessage = messages.first(where: { $0.validationError != nil }) {
            return invalidMessage.validationError
        }
        do {
            try AttachmentCompatibility.validate(
                messages.flatMap(\.attachments),
                for: modalityCapabilities
            )
        } catch {
            return error.localizedDescription
        }
        guard tools.count <= Self.maximumTools else {
            return "Inference request contains too many tool definitions."
        }
        guard tools.allSatisfy(\.isValid) else {
            return "Inference request contains an invalid tool definition."
        }
        guard Set(tools.map(\.name)).count == tools.count else {
            return "Inference tool names must be unique."
        }
        return nil
    }
}

struct InferenceUsage: Equatable, Sendable {
    let inputTokens: Int?
    let outputTokens: Int?
    let cacheReadTokens: Int?

    init(inputTokens: Int? = nil, outputTokens: Int? = nil, cacheReadTokens: Int? = nil) {
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheReadTokens = cacheReadTokens
    }

    var isValid: Bool {
        [inputTokens, outputTokens, cacheReadTokens]
            .compactMap { $0 }
            .allSatisfy { $0 >= 0 }
    }
}

/// A provider-supplied retry hint that has passed the application's strict bounds.
struct InferenceRetryAfter: Equatable, Sendable {
    static let maximumSeconds = 300

    let seconds: Int

    init?(seconds: Int) {
        guard (1...Self.maximumSeconds).contains(seconds) else { return nil }
        self.seconds = seconds
    }
}

/// Stable, provider-neutral failures emitted by inference adapters.
/// Adapters must translate HTTP/SDK failures into this contract.
enum InferenceEngineError: Error, Equatable, Sendable {
    case authenticationRequired
    case rateLimited(retryAfter: InferenceRetryAfter?)
    case networkUnavailable
    case serviceUnavailable(retryAfter: InferenceRetryAfter?)
    case invalidResponse
    case modelNotFound
    case contextWindowExceeded
    case unsupportedRequest
}

enum InferenceFinishReason: String, Equatable, Sendable {
    case stop
    case length
    case toolCalls
    case other
}

enum InferenceEvent: Equatable, Sendable {
    case textDelta(String)
    case toolCall(ToolCall)
    case usage(InferenceUsage)
    case completed(InferenceFinishReason)
}

/// Engine adapters translate native/provider events into this app-owned stream.
/// The stream must finish or throw on completion/failure and stop work when its
/// consuming task is cancelled. Provider SDK types must not cross this boundary.
protocol InferenceEngine: Sendable {
    var identifier: String { get }
    func stream(for request: InferenceRequest) -> AsyncThrowingStream<InferenceEvent, Error>
}
