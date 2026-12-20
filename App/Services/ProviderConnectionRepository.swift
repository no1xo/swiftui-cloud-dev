import Combine
import Foundation

enum ProviderConnectionRepositoryError: Error, Equatable, LocalizedError {
    case invalidName
    case missingAPIKey
    case invalidAPIKey
    case invalidBaseURL(String)
    case persistenceFailure

    var errorDescription: String? {
        switch self {
        case .invalidName:
            return "Bağlantı adı boş olamaz."
        case .missingAPIKey:
            return "API anahtarı boş olamaz."
        case .invalidAPIKey:
            return "API anahtarı geçersiz veya güvenli uzunluk sınırını aşıyor."
        case .invalidBaseURL(let reason):
            return reason
        case .persistenceFailure:
            return "Bağlantı bilgileri güvenli biçimde kaydedilemedi."
        }
    }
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

        if let data = defaults.object(forKey: storageKey) as? Data,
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

        guard !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ProviderConnectionRepositoryError.missingAPIKey
        }
        guard apiKey.utf8.count <= 4_096,
              apiKey.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else {
            throw ProviderConnectionRepositoryError.invalidAPIKey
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

        _ = try credentialStore.save(apiKey, reference: reference)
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
