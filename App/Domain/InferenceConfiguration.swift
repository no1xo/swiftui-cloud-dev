import Foundation

struct InferenceConfiguration: Codable, Equatable, Sendable {
    var contextSize: Int
    var maximumOutputTokens: Int
    var temperature: Double

    static let defaults = InferenceConfiguration(
        contextSize: 4096,
        maximumOutputTokens: 512,
        temperature: 0.7
    )

    var validationError: String? {
        guard contextSize > 0 else {
            return "Context size must be greater than zero."
        }
        guard maximumOutputTokens > 0 else {
            return "Maximum output tokens must be greater than zero."
        }
        guard maximumOutputTokens <= contextSize else {
            return "Maximum output tokens cannot exceed context size."
        }
        guard (0.0...2.0).contains(temperature) else {
            return "Temperature must be between 0 and 2."
        }
        return nil
    }

    var isValid: Bool {
        validationError == nil
    }
}
