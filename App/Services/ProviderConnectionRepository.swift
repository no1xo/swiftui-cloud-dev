import Combine
import Foundation

enum ProviderConnectionRepositoryError: Error, Equatable, LocalizedError {
    case invalidName
    case missingAPIKey
    case invalidAPIKey
    case invalidBaseURL(String)
    case persistenceFailure
    case invalidModelMetadata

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
        case .invalidModelMetadata:
            return "Model yetenekleri veya protokol bilgileri geçersiz."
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


/// Persists non-secret endpoint metadata and explicit capability evidence per
/// connection/model pair. Discovery refreshes descriptive fields but never
/// overwrites user-confirmed capability settings.
@MainActor
final class ModelEndpointMetadataRepository: ObservableObject {
    static let shared = ModelEndpointMetadataRepository()

    @Published private(set) var endpoints: [ModelEndpoint] = []

    private let defaults: UserDefaults
    private let storageKey: String

    init(
        defaults: UserDefaults = .standard,
        storageKey: String = "modelEndpointMetadata.v1"
    ) {
        self.defaults = defaults
        self.storageKey = storageKey
        if let data = defaults.object(forKey: storageKey) as? Data,
           let decoded = try? JSONDecoder().decode([ModelEndpoint].self, from: data) {
            endpoints = decoded
        }
    }

    func models(for connectionID: UUID) -> [ModelEndpoint] {
        endpoints.filter { $0.connectionID == connectionID }
    }

    @discardableResult
    func mergeDiscovered(_ discovered: [ModelEndpoint]) throws -> [ModelEndpoint] {
        guard discovered.allSatisfy({ $0.validationError == nil }),
              Set(discovered.map { "\($0.connectionID.uuidString)|\($0.modelID)" }).count == discovered.count else {
            throw ProviderConnectionRepositoryError.invalidModelMetadata
        }

        let connectionIDs = Set(discovered.map(\.connectionID))
        let retained = endpoints.filter { !connectionIDs.contains($0.connectionID) }
        let merged = discovered.map { fresh -> ModelEndpoint in
            let stored = endpoints.first(where: {
                $0.connectionID == fresh.connectionID && $0.modelID == fresh.modelID
            })
            let isChatCompletions = fresh.apiProtocol == .openAIChatCompletions
            let modalities = ModelModalityCapabilities(
                images: stored?.modalityCapabilities.images ?? fresh.modalityCapabilities.images,
                videos: isChatCompletions ? .unsupported : (stored?.modalityCapabilities.videos ?? fresh.modalityCapabilities.videos),
                documents: isChatCompletions ? .unsupported : (stored?.modalityCapabilities.documents ?? fresh.modalityCapabilities.documents)
            )
            return ModelEndpoint(
                id: stored?.id ?? fresh.id,
                connectionID: fresh.connectionID,
                modelID: fresh.modelID,
                displayName: fresh.displayName,
                apiProtocol: stored?.apiProtocol ?? fresh.apiProtocol,
                contextWindow: stored?.contextWindow ?? fresh.contextWindow,
                supportsStreaming: stored?.supportsStreaming ?? fresh.supportsStreaming,
                supportsTools: stored?.supportsTools ?? fresh.supportsTools,
                supportsVision: stored?.supportsVision ?? fresh.supportsVision,
                modalityCapabilities: modalities
            )
        }

        try persist(retained + merged)
        return merged
    }

    func update(_ endpoint: ModelEndpoint) throws {
        guard endpoint.validationError == nil else {
            throw ProviderConnectionRepositoryError.invalidModelMetadata
        }
        var candidate = endpoints
        if let index = candidate.firstIndex(where: {
            $0.connectionID == endpoint.connectionID && $0.modelID == endpoint.modelID
        }) {
            candidate[index] = endpoint
        } else {
            candidate.append(endpoint)
        }
        try persist(candidate)
    }

    func remove(connectionID: UUID) throws {
        try persist(endpoints.filter { $0.connectionID != connectionID })
    }

    private func persist(_ candidate: [ModelEndpoint]) throws {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            defaults.set(try encoder.encode(candidate), forKey: storageKey)
            endpoints = candidate
        } catch {
            throw ProviderConnectionRepositoryError.persistenceFailure
        }
    }
}
