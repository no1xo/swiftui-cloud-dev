import Foundation

/// Opaque credential access contract shared by provider adapters.
/// Implementations must not expose credential material through persisted models.
protocol CredentialStoring: Sendable {
    @discardableResult
    func save(_ credential: String, reference: String) throws -> String
    func read(reference: String) throws -> String
    func delete(reference: String) throws
}
