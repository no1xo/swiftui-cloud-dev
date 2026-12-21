import Foundation
import XCTest
@testable import SwiftUICloudDev

private final class CatalogTestCredentialStore: CredentialStoring {
    var values: [String: String] = [:]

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

private final class CatalogStubURLProtocol: URLProtocol {
    static var requestHandler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.requestHandler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

final class ProviderModelCatalogTests: XCTestCase {
    override func tearDown() {
        CatalogStubURLProtocol.requestHandler = nil
        super.tearDown()
    }

    func testOpenAIModelDiscoveryUsesBearerAuthenticationAndMapsChatProtocol() async throws {
        let (catalog, credentials) = makeCatalog()
        let connection = makeConnection(provider: .openAI, key: "openai-test-key")
        credentials.values["ref-openai"] = "openai-test-key"

        CatalogStubURLProtocol.requestHandler = { request in
            XCTAssertEqual(request.url?.absoluteString, "https://api.openai.com/v1/models")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer openai-test-key")
            let data = Data(#"{"data":[{"id":"gpt-test"}]}"#.utf8)
            return (self.response(for: request, status: 200), data)
        }

        let models = try await catalog.fetchModels(for: connection)

        XCTAssertEqual(models.map(\.modelID), ["gpt-test"])
        XCTAssertEqual(models.first?.apiProtocol, .openAIChatCompletions)
        XCTAssertEqual(models.first?.connectionID, connection.id)
        XCTAssertFalse(try XCTUnwrap(models.first).supportsStreaming)
        XCTAssertEqual(models.first?.modalityCapabilities, .unknown)
    }

    func testGeminiDiscoveryUsesAPIKeyHeaderAndNormalizesModelName() async throws {
        let (catalog, credentials) = makeCatalog()
        let connection = makeConnection(provider: .gemini, key: "gemini-test-key")
        credentials.values["ref-gemini"] = "gemini-test-key"

        CatalogStubURLProtocol.requestHandler = { request in
            XCTAssertEqual(request.url?.absoluteString, "https://generativelanguage.googleapis.com/v1beta/models")
            XCTAssertEqual(request.value(forHTTPHeaderField: "x-goog-api-key"), "gemini-test-key")
            XCTAssertNil(request.url?.query)
            let data = Data(#"{"models":[{"name":"models/gemini-test","displayName":"Gemini Test"}]}"#.utf8)
            return (self.response(for: request, status: 200), data)
        }

        let models = try await catalog.fetchModels(for: connection)

        XCTAssertEqual(models.first?.modelID, "gemini-test")
        XCTAssertEqual(models.first?.displayName, "Gemini Test")
        XCTAssertEqual(models.first?.apiProtocol, .geminiGenerateContent)
    }

    func testClaudeDiscoveryUsesRequiredHeaders() async throws {
        let (catalog, credentials) = makeCatalog()
        let connection = makeConnection(provider: .claude, key: "claude-test-key")
        credentials.values["ref-claude"] = "claude-test-key"

        CatalogStubURLProtocol.requestHandler = { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), "claude-test-key")
            XCTAssertEqual(request.value(forHTTPHeaderField: "anthropic-version"), "2023-06-01")
            let data = Data(#"{"data":[{"id":"claude-test","display_name":"Claude Test"}]}"#.utf8)
            return (self.response(for: request, status: 200), data)
        }

        let models = try await catalog.fetchModels(for: connection)

        XCTAssertEqual(models.first?.modelID, "claude-test")
        XCTAssertEqual(models.first?.displayName, "Claude Test")
        XCTAssertEqual(models.first?.apiProtocol, .anthropicMessages)
    }

    func testRedirectIsNotFollowedToAnotherHost() async throws {
        let (catalog, credentials) = makeCatalog()
        let connection = makeConnection(provider: .openAI, key: "secret")
        credentials.values["ref-openai"] = "secret"
        var requestCount = 0

        CatalogStubURLProtocol.requestHandler = { request in
            requestCount += 1
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 302,
                httpVersion: "HTTP/1.1",
                headerFields: ["Location": "https://attacker.example/collect"]
            )!
            return (response, Data())
        }

        do {
            _ = try await catalog.fetchModels(for: connection)
            XCTFail("Redirect response must not be accepted.")
        } catch let error as ProviderAPIError {
            XCTAssertEqual(error, .httpStatus(302))
        }
        XCTAssertEqual(requestCount, 1)
    }

    func testOversizedProviderResponseIsRejected() async throws {
        let (catalog, credentials) = makeCatalog()
        let connection = makeConnection(provider: .openAI, key: "secret")
        credentials.values["ref-openai"] = "secret"

        CatalogStubURLProtocol.requestHandler = { request in
            let payload = Data(repeating: 0x20, count: ProviderModelCatalog.maximumResponseBytes + 1)
            return (self.response(for: request, status: 200), payload)
        }

        do {
            _ = try await catalog.fetchModels(for: connection)
            XCTFail("Oversized response must be rejected.")
        } catch let error as ProviderAPIError {
            XCTAssertEqual(error, .responseTooLarge)
        }
    }

    func testNonSuccessStatusDoesNotExposeResponseBody() async throws {
        let (catalog, credentials) = makeCatalog()
        let connection = makeConnection(provider: .openAI, key: "secret")
        credentials.values["ref-openai"] = "secret"

        CatalogStubURLProtocol.requestHandler = { request in
            let data = Data(#"{"error":"secret diagnostic payload"}"#.utf8)
            return (self.response(for: request, status: 401), data)
        }

        do {
            _ = try await catalog.fetchModels(for: connection)
            XCTFail("Expected an HTTP status error.")
        } catch let error as ProviderAPIError {
            XCTAssertEqual(error, .httpStatus(401))
            XCTAssertFalse(error.localizedDescription.contains("secret"))
        }
    }

    private func makeCatalog() -> (ProviderModelCatalog, CatalogTestCredentialStore) {
        let credentials = CatalogTestCredentialStore()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CatalogStubURLProtocol.self]
        let session = URLSession(
            configuration: configuration,
            delegate: RejectingRedirectDelegate(),
            delegateQueue: nil
        )
        return (ProviderModelCatalog(credentialStore: credentials, session: session), credentials)
    }

    private func makeConnection(provider: AIProvider, key: String) -> ProviderConnection {
        let reference: String
        switch provider {
        case .openAI: reference = "ref-openai"
        case .gemini: reference = "ref-gemini"
        case .claude: reference = "ref-claude"
        default: reference = "ref-other"
        }
        return ProviderConnection(
            name: provider.displayName,
            provider: provider,
            credentialReference: reference
        )
    }

    private func response(for request: URLRequest, status: Int) -> HTTPURLResponse {
        HTTPURLResponse(
            url: request.url!,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
    }
}
