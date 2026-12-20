import Foundation

struct ServerConfiguration: Codable, Equatable, Sendable {
    var port: UInt16
    var allowsLocalNetworkAccess: Bool

    static let defaults = ServerConfiguration(
        port: 8080,
        allowsLocalNetworkAccess: true
    )

    var isValid: Bool {
        port > 0
    }
}
