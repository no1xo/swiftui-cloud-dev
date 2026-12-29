import Foundation

/// Capability evidence is positive only when the provider/model explicitly
/// confirms support. Unknown must never be treated as supported or unsupported.
enum ModelCapabilityStatus: String, Codable, Equatable, Sendable {
    case supported
    case unsupported
    case unknown

    var isSupported: Bool { self == .supported }
}

struct InferenceCapabilities: Codable, Equatable, Sendable {
    let streaming: ModelCapabilityStatus
    let toolCalling: ModelCapabilityStatus
    let vision: ModelCapabilityStatus
    let cancellation: ModelCapabilityStatus
    let contextWindowTokens: Int?

    init(
        streaming: ModelCapabilityStatus = .unknown,
        toolCalling: ModelCapabilityStatus = .unknown,
        vision: ModelCapabilityStatus = .unknown,
        cancellation: ModelCapabilityStatus = .unknown,
        contextWindowTokens: Int? = nil
    ) {
        self.streaming = streaming
        self.toolCalling = toolCalling
        self.vision = vision
        self.cancellation = cancellation
        self.contextWindowTokens = contextWindowTokens
    }

    var validationError: String? {
        if let contextWindowTokens, contextWindowTokens <= 0 {
            return "Context window must be greater than zero."
        }
        return nil
    }

    static let unknown = InferenceCapabilities()
}
