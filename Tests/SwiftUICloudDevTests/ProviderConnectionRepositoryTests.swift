import XCTest
@testable import SwiftUICloudDev

private final class InMemoryCredentialStore: CredentialStoring {
    private(set) var values: [String: String] = [:]

    func save(_ credential: String, reference: String) throws -> String {
        values[reference] = credential
        return reference
    }

    func read(reference: String) throws -> String {
        guard let value = values[reference] else {
            throw CredentialStoreError.itemNotFound
        }
        return value
    }

    func delete(reference: String) throws {
        values.removeValue(forKey: reference)
    }
}

@MainActor
final class ProviderConnectionRepositoryTests: XCTestCase {
    func testAddPersistsMetadataButNotAPIKey() throws {
        let defaults = makeDefaults()
        let credentials = InMemoryCredentialStore()
        let repository = ProviderConnectionRepository(
            defaults: defaults,
            credentialStore: credentials
        )

        try repository.addConnection(
            name: "Personal OpenAI",
            provider: .openAI,
            baseURL: nil,
            apiKey: "test-secret-value"
        )

        XCTAssertEqual(repository.connections.count, 1)
        XCTAssertEqual(repository.connections[0].name, "Personal OpenAI")
        XCTAssertTrue(repository.connections[0].isReadyForRequests)
        XCTAssertEqual(credentials.values.count, 1)

        let storedData = try XCTUnwrap(defaults.object(forKey: "providerConnections.v1") as? Data)
        let storedMetadata = String(decoding: storedData, as: UTF8.self)
        XCTAssertFalse(storedMetadata.contains("test-secret-value"))
        XCTAssertTrue(storedMetadata.contains(repository.connections[0].credentialReference ?? ""))
    }

    func testRemovingConnectionDeletesItsKeychainCredentialAndMetadata() throws {
        let defaults = makeDefaults()
        let credentials = InMemoryCredentialStore()
        let repository = ProviderConnectionRepository(
            defaults: defaults,
            credentialStore: credentials
        )

        try repository.addConnection(
            name: "Gemini",
            provider: .gemini,
            baseURL: nil,
            apiKey: "gemini-secret"
        )
        let connection = try XCTUnwrap(repository.connections.first)
        let reference = try XCTUnwrap(connection.credentialReference)

        try repository.removeConnection(id: connection.id)

        XCTAssertTrue(repository.connections.isEmpty)
        XCTAssertNil(credentials.values[reference])
        let storedData = try XCTUnwrap(defaults.object(forKey: "providerConnections.v1") as? Data)
        XCTAssertEqual(try JSONDecoder().decode([ProviderConnection].self, from: storedData), [])
    }

    func testInvalidConnectionDoesNotWriteCredential() {
        let defaults = makeDefaults()
        let credentials = InMemoryCredentialStore()
        let repository = ProviderConnectionRepository(
            defaults: defaults,
            credentialStore: credentials
        )

        XCTAssertThrowsError(
            try repository.addConnection(
                name: "Insecure gateway",
                provider: .openAICompatible,
                baseURL: "http://gateway.example/v1",
                apiKey: "secret"
            )
        )

        XCTAssertTrue(repository.connections.isEmpty)
        XCTAssertTrue(credentials.values.isEmpty)
        XCTAssertNil(defaults.object(forKey: "providerConnections.v1") as? Data)
    }

    func testAPIKeyRejectsHeaderInjectionAndExcessiveLengthBeforeKeychainWrite() {
        let defaults = makeDefaults()
        let credentials = InMemoryCredentialStore()
        let repository = ProviderConnectionRepository(
            defaults: defaults,
            credentialStore: credentials
        )

        for hostileKey in ["valid-prefix\r\nX-Injected: yes", String(repeating: "A", count: 4_097)] {
            XCTAssertThrowsError(
                try repository.addConnection(
                    name: "Hostile credential",
                    provider: .openAI,
                    baseURL: nil,
                    apiKey: hostileKey
                )
            )
        }

        XCTAssertTrue(credentials.values.isEmpty)
        XCTAssertTrue(repository.connections.isEmpty)
    }

    func testEnabledStatePersistsAcrossRepositoryInstances() throws {
        let defaults = makeDefaults()
        let credentials = InMemoryCredentialStore()
        let repository = ProviderConnectionRepository(
            defaults: defaults,
            credentialStore: credentials
        )
        try repository.addConnection(
            name: "Claude",
            provider: .claude,
            baseURL: nil,
            apiKey: "claude-secret"
        )
        let connectionID = try XCTUnwrap(repository.connections.first?.id)

        try repository.setEnabled(false, for: connectionID)

        let reloaded = ProviderConnectionRepository(
            defaults: defaults,
            credentialStore: credentials
        )
        XCTAssertEqual(reloaded.connections.first?.isEnabled, false)
    }

    @MainActor
    func testModelEndpointMetadataPersistsExplicitCapabilitiesAcrossDiscoveryRefresh() throws {
        let defaults = makeDefaults()
        let storageKey = "ModelEndpointMetadataRepositoryTests.\(UUID().uuidString)"
        let connectionID = UUID()
        let repository = ModelEndpointMetadataRepository(
            defaults: defaults,
            storageKey: storageKey
        )
        let discovered = ModelEndpoint(
            connectionID: connectionID,
            modelID: "model-a",
            displayName: "Model A",
            apiProtocol: .openAIChatCompletions
        )
        let initial = try XCTUnwrap(repository.mergeDiscovered([discovered]).first)
        var configured = initial
        configured.supportsStreaming = true
        configured.supportsTools = true
        configured.modalityCapabilities.images = .supported
        try repository.update(configured)

        let reloaded = ModelEndpointMetadataRepository(
            defaults: defaults,
            storageKey: storageKey
        )
        let refreshed = try XCTUnwrap(
            reloaded.mergeDiscovered([
                ModelEndpoint(
                    connectionID: connectionID,
                    modelID: "model-a",
                    displayName: "Model A (updated)",
                    apiProtocol: .openAIChatCompletions
                )
            ]).first
        )

        XCTAssertEqual(refreshed.id, initial.id)
        XCTAssertEqual(refreshed.displayName, "Model A (updated)")
        XCTAssertTrue(refreshed.supportsStreaming)
        XCTAssertTrue(refreshed.supportsTools)
        XCTAssertEqual(refreshed.modalityCapabilities.images, .supported)
        XCTAssertEqual(refreshed.modalityCapabilities.videos, .unsupported)
        XCTAssertEqual(refreshed.modalityCapabilities.documents, .unsupported)
    }

    @MainActor
    func testModelEndpointCapabilitiesAreIsolatedByConnection() throws {
        let defaults = makeDefaults()
        let storageKey = "ModelEndpointMetadataRepositoryTests.\(UUID().uuidString)"
        let firstConnectionID = UUID()
        let secondConnectionID = UUID()
        let repository = ModelEndpointMetadataRepository(defaults: defaults, storageKey: storageKey)
        let first = ModelEndpoint(
            connectionID: firstConnectionID,
            modelID: "shared-model-id",
            displayName: "First endpoint",
            apiProtocol: .openAIChatCompletions
        )
        let second = ModelEndpoint(
            connectionID: secondConnectionID,
            modelID: "shared-model-id",
            displayName: "Second endpoint",
            apiProtocol: .openAIChatCompletions
        )
        let discovered = try repository.mergeDiscovered([first, second])
        var configuredFirst = try XCTUnwrap(discovered.first(where: { $0.connectionID == firstConnectionID }))
        configuredFirst.supportsStreaming = true
        try repository.update(configuredFirst)

        let reloaded = ModelEndpointMetadataRepository(defaults: defaults, storageKey: storageKey)
        let refreshed = try reloaded.mergeDiscovered([second])
        let refreshedSecond = try XCTUnwrap(refreshed.first)
        let retainedFirst = try XCTUnwrap(reloaded.models(for: firstConnectionID).first)

        XCTAssertFalse(refreshedSecond.supportsStreaming)
        XCTAssertTrue(retainedFirst.supportsStreaming)
        XCTAssertNotEqual(refreshedSecond.id, retainedFirst.id)
    }

    private func makeDefaults() -> UserDefaults {
        let suiteName = "ProviderConnectionRepositoryTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        return defaults
    }
}
