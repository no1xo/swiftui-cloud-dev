import Combine
import Foundation

enum ProviderConnectionRepositoryError: Error, Equatable {
    case invalidName
    case missingAPIKey
    case invalidBaseURL(String)
    case persistenceFailure
}

@MainActor
final class ProviderConnectionRepository: ObservableObject {
    @Published private(set) var connections: [ProviderConnection] = []

    private let defaults: UserDefaults
    private let credentialStore: CredentialStoring
    private let storageKey: String

    init(
        defaults: UserDefaults = .standard,
        credentialStore: CredentialStoring = KeychainCredentialStore(),
        storageKey: String = "providerConnections.v1"
    ) {
        self.defaults = defaults
        self.credentialStore = credentialStore
        self.storageKey = storageKey

        if let data = defaults.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([ProviderConnection].self, from: data) {
            connections = decoded
        }
    }

    func addConnection(
        name: String,
        provider: AIProvider,
        baseURL: String?,
        apiKey: String
    ) throws {
        let normalizedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedName.isEmpty else {
            throw ProviderConnectionRepositoryError.invalidName
        }

        let normalizedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedKey.isEmpty else {
            throw ProviderConnectionRepositoryError.missingAPIKey
        }

        let normalizedURL = baseURL?.trimmingCharacters(in: .whitespacesAndNewlines)
        let reference = UUID().uuidString
        let connection = ProviderConnection(
            name: normalizedName,
            provider: provider,
            baseURL: normalizedURL,
            credentialReference: reference
        )
        if let validationError = connection.validationError {
            throw ProviderConnectionRepositoryError.invalidBaseURL(validationError)
        }

        _ = try credentialStore.save(normalizedKey, reference: reference)
        do {
            try persist(connections + [connection])
            connections.append(connection)
        } catch {
            try? credentialStore.delete(reference: reference)
            throw error
        }
    }

    func removeConnection(id: UUID) throws {
        guard let connection = connections.first(where: { $0.id == id }) else {
            return
        }

        if let reference = connection.credentialReference {
            try credentialStore.delete(reference: reference)
        }

        try persist(connections.filter { $0.id != id })
        connections.removeAll { $0.id == id }
    }

    func setEnabled(_ isEnabled: Bool, for id: UUID) throws {
        var updated = connections
        guard let index = updated.firstIndex(where: { $0.id == id }) else {
            return
        }
        updated[index].isEnabled = isEnabled
        try persist(updated)
        connections = updated
    }

    private func persist(_ value: [ProviderConnection]) throws {
        do {
            let data = try JSONEncoder().encode(value)
            defaults.set(data, forKey: storageKey)
        } catch {
            throw ProviderConnectionRepositoryError.persistenceFailure
        }
    }
}
