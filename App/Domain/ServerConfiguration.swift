import Foundation

struct ServerConfiguration: Codable, Equatable, Sendable {
    var port: UInt16
    var allowsLocalNetworkAccess: Bool

    /// Local network exposure is opt-in; a newly created configuration is private.
    static let defaults = ServerConfiguration(
        port: 8080,
        allowsLocalNetworkAccess: false
    )

    var isValid: Bool {
        port > 0
    }
}
