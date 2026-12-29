import Foundation

struct InferenceConfiguration: Codable, Equatable, Sendable {
    var temperature: Double

    static let defaults = InferenceConfiguration(temperature: 0.7)

    init(temperature: Double = 0.7) {
        self.temperature = temperature
    }

    var validationError: String? {
        guard (0.0...2.0).contains(temperature) else {
            return "Temperature must be between 0 and 2."
        }
        return nil
    }

    var isValid: Bool {
        validationError == nil
    }

    // Ignore legacy app-imposed context/output limits when loading older configs.
    private enum CodingKeys: String, CodingKey {
        case temperature
        case contextSize
        case maximumOutputTokens
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        temperature = try container.decodeIfPresent(Double.self, forKey: .temperature) ?? 0.7
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(temperature, forKey: .temperature)
    }
}
