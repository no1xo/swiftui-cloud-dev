import XCTest
@testable import SwiftUICloudDev

final class ProviderConfigurationTests: XCTestCase {
    func testBuiltInProvidersHaveExpectedDefaults() {
        XCTAssertEqual(AIProvider.openAI.defaultBaseURL, "https://api.openai.com/v1")
        XCTAssertEqual(AIProvider.gemini.defaultAuthentication, .googleAPIKey)
        XCTAssertEqual(AIProvider.claude.defaultAuthentication, .apiKeyHeader)
        XCTAssertNil(AIProvider.openAICompatible.defaultBaseURL)
    }

    func testMultipleConnectionsCanRepresentSeparateAccounts() {
        let first = ProviderConnection(
            name: "OpenAI Personal",
            provider: .openAI,
            credentialReference: "keychain.openai.personal"
        )
        let second = ProviderConnection(
            name: "OpenAI Work",
            provider: .openAI,
            credentialReference: "keychain.openai.work"
        )

        XCTAssertNotEqual(first.id, second.id)
        XCTAssertNotEqual(first.credentialReference, second.credentialReference)
        XCTAssertTrue(first.isReadyForRequests)
        XCTAssertTrue(second.isReadyForRequests)
    }

    func testOpenAICompatibleConnectionRequiresExplicitBaseURLAndCredential() {
        let missingURL = ProviderConnection(
            name: "Gateway",
            provider: .openAICompatible,
            credentialReference: "gateway-key"
        )
        let configured = ProviderConnection(
            name: "Gateway",
            provider: .openAICompatible,
            baseURL: "https://gateway.example/v1",
            credentialReference: "gateway-key"
        )

        XCTAssertNotNil(missingURL.validationError)
        XCTAssertTrue(configured.isReadyForRequests)
    }

    func testEndpointOriginShowsHostAndPortWithoutCustomPath() {
        let gateway = ProviderConnection(
            name: "Gateway",
            provider: .openAICompatible,
            baseURL: "https://gateway.example:8443/private/tenant-route",
            credentialReference: "gateway-key"
        )
        let localIPv6 = ProviderConnection(
            name: "Local IPv6",
            provider: .openAICompatible,
            baseURL: "http://[::1]:8080/v1",
            credentialReference: "local-key"
        )
        let openAI = ProviderConnection(
            name: "OpenAI",
            provider: .openAI,
            credentialReference: "openai-key"
        )

        XCTAssertEqual(gateway.endpointOrigin, "https://gateway.example:8443")
        XCTAssertEqual(localIPv6.endpointOrigin, "http://[::1]:8080")
        XCTAssertNil(localIPv6.validationError)
        XCTAssertTrue(localIPv6.isReadyForRequests)
        XCTAssertEqual(openAI.endpointOrigin, "https://api.openai.com")
    }

    func testRemoteConnectionsRejectInsecureAndCredentialBearingURLs() {
        let insecure = ProviderConnection(
            name: "Insecure",
            provider: .openAICompatible,
            baseURL: "http://gateway.example/v1",
            credentialReference: "gateway-key"
        )
        let embeddedSecret = ProviderConnection(
            name: "Embedded secret",
            provider: .openAICompatible,
            baseURL: "https://user:password@gateway.example/v1",
            credentialReference: "gateway-key"
        )
        let localLoopback = ProviderConnection(
            name: "Local gateway",
            provider: .openAICompatible,
            baseURL: "http://127.0.0.1:8080/v1",
            credentialReference: "local-key"
        )

        XCTAssertNotNil(insecure.validationError)
        XCTAssertNotNil(embeddedSecret.validationError)
        XCTAssertNil(localLoopback.validationError)
    }

    func testProviderURLRejectsControlCharactersAndInvalidPorts() {
        let controlCharacterURL = ProviderConnection(
            name: "Malformed",
            provider: .openAICompatible,
            baseURL: "https://gateway.example/v1\nInjected: yes",
            credentialReference: "key-ref"
        )
        let invalidPortURL = ProviderConnection(
            name: "Invalid port",
            provider: .openAICompatible,
            baseURL: "https://gateway.example:70000/v1",
            credentialReference: "key-ref"
        )

        XCTAssertNotNil(controlCharacterURL.validationError)
        XCTAssertNotNil(invalidPortURL.validationError)
    }

    func testProviderURLValidationSurvivesMalformedInputStressSet() {
        let hostileInputs = (0..<1_000).map { index in
            "https://host-\\(index).example/v1?key=secret#fragment"
        } + [
            "javascript:alert(1)",
            "file:///etc/passwd",
            "http://127.0.0.1.evil.example/v1",
            "https://user:pass@example.com/v1",
            "https://example.com\r\nAuthorization: Bearer injected"
        ]

        for candidate in hostileInputs {
            let connection = ProviderConnection(
                name: "Stress",
                provider: .openAICompatible,
                baseURL: candidate,
                credentialReference: "opaque-reference"
            )
            XCTAssertNotNil(connection.validationError, "Accepted hostile URL: \\(candidate)")
        }
    }

    func testCredentialIsRepresentedOnlyByKeychainReference() throws {
        let connection = ProviderConnection(
            name: "Gemini",
            provider: .gemini,
            credentialReference: "provider.gemini.account-1"
        )
        let data = try JSONEncoder().encode(connection)
        let serialized = String(decoding: data, as: UTF8.self)

        XCTAssertTrue(serialized.contains("provider.gemini.account-1"))
        XCTAssertFalse(serialized.contains("apiKey"))
        XCTAssertFalse(serialized.contains("secret"))
    }

    func testPendingCloudConsentInvalidatesChangedDestinationAndCapabilities() {
        let connectionID = UUID()
        let connection = ProviderConnection(
            id: connectionID,
            name: "Gateway",
            provider: .openAICompatible,
            baseURL: "https://one.example/v1",
            credentialReference: "gateway-key"
        )
        let model = ModelEndpoint(
            connectionID: connectionID,
            modelID: "model-v1",
            displayName: "Model",
            apiProtocol: .openAIChatCompletions,
            supportsStreaming: true
        )
        let pending = PendingCloudSend(
            prompt: "hello",
            attachments: [],
            connection: connection,
            model: model
        )

        XCTAssertTrue(pending.matches(currentConnection: connection, currentModel: model))

        let changedDestination = ProviderConnection(
            id: connectionID,
            name: "Gateway",
            provider: .openAICompatible,
            baseURL: "https://two.example/v1",
            credentialReference: "gateway-key"
        )
        XCTAssertFalse(pending.matches(currentConnection: changedDestination, currentModel: model))

        let changedCredential = ProviderConnection(
            id: connectionID,
            name: "Gateway",
            provider: .openAICompatible,
            baseURL: "https://one.example/v1",
            credentialReference: "rotated-key"
        )
        XCTAssertFalse(pending.matches(currentConnection: changedCredential, currentModel: model))

        let changedCapabilities = ModelEndpoint(
            id: model.id,
            connectionID: connectionID,
            modelID: "model-v1",
            displayName: "Model",
            apiProtocol: .openAIChatCompletions,
            supportsStreaming: false
        )
        XCTAssertFalse(pending.matches(currentConnection: connection, currentModel: changedCapabilities))

        let disabledConnection = ProviderConnection(
            id: connectionID,
            name: "Gateway",
            provider: .openAICompatible,
            baseURL: "https://one.example/v1",
            credentialReference: "gateway-key",
            isEnabled: false
        )
        XCTAssertFalse(pending.matches(currentConnection: disabledConnection, currentModel: model))
        XCTAssertFalse(pending.matches(currentConnection: nil, currentModel: model))
        XCTAssertFalse(pending.matches(currentConnection: connection, currentModel: nil))
    }

    func testModelEndpointValidatesModelIdentityAndContext() {
        let valid = ModelEndpoint(
            connectionID: UUID(),
            modelID: "claude-model",
            displayName: "Claude",
            apiProtocol: .anthropicMessages,
            contextWindow: 8192,
            supportsStreaming: true
        )
        let invalid = ModelEndpoint(
            connectionID: UUID(),
            modelID: " ",
            displayName: " ",
            apiProtocol: .openAIChatCompletions,
            contextWindow: 0
        )

        XCTAssertNil(valid.validationError)
        XCTAssertNotNil(invalid.validationError)
    }

    func testRoutingPolicyRequiresTargetsForSelectedStrategy() {
        XCTAssertNil(RoutingPolicy.manual.validationError)
        XCTAssertNotNil(
            RoutingPolicy(strategy: .preferred, preferredEndpointID: nil, fallbackEndpointIDs: []).validationError
        )
        XCTAssertNotNil(
            RoutingPolicy(strategy: .fallback, preferredEndpointID: nil, fallbackEndpointIDs: []).validationError
        )
        XCTAssertNil(
            RoutingPolicy(strategy: .fallback, preferredEndpointID: nil, fallbackEndpointIDs: [UUID()]).validationError
        )
    }

    func testPricingAndUsageRejectNegativeOrNonFiniteValues() {
        let validPricing = PricingProfile(
            endpointID: UUID(),
            inputUSDPerMillionTokens: 1.0,
            outputUSDPerMillionTokens: 2.0
        )
        let invalidPricing = PricingProfile(
            endpointID: UUID(),
            inputUSDPerMillionTokens: -1.0,
            outputUSDPerMillionTokens: .infinity
        )
        let validUsage = UsageRecord(
            connectionID: UUID(),
            endpointID: UUID(),
            inputTokens: 100,
            outputTokens: 50,
            estimatedCostUSD: 0.001,
            costSource: .locallyEstimated
        )
        let invalidUsage = UsageRecord(
            connectionID: UUID(),
            endpointID: UUID(),
            inputTokens: -1,
            outputTokens: 50
        )

        XCTAssertTrue(validPricing.isValid)
        XCTAssertFalse(invalidPricing.isValid)
        XCTAssertTrue(validUsage.isValid)
        XCTAssertFalse(invalidUsage.isValid)
    }
}
