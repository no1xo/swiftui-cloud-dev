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
