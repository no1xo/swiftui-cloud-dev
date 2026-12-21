import XCTest
@testable import SwiftUICloudDev

@MainActor
final class WebSearchSettingsRepositoryTests: XCTestCase {
    func testSettingsAreOptInAndPersistAcrossRepositoryInstances() throws {
        let defaults = try makeDefaults()
        let key = "web-search-\(UUID().uuidString)"
        let repository = WebSearchSettingsRepository(defaults: defaults, storageKey: key)

        XCTAssertFalse(repository.isEnabled)
        XCTAssertNil(repository.configuration)

        repository.endpointURL = "https://search.example/query"
        repository.queryParameterName = "query"
        repository.isEnabled = true

        let restored = WebSearchSettingsRepository(defaults: defaults, storageKey: key)
        XCTAssertTrue(restored.isEnabled)
        XCTAssertEqual(restored.endpointURL, "https://search.example/query")
        XCTAssertEqual(restored.queryParameterName, "query")
        XCTAssertEqual(restored.configuration?.endpointURL.absoluteString, "https://search.example/query")
    }

    func testInvalidOrDisabledConfigurationNeverEnablesSearch() throws {
        let defaults = try makeDefaults()
        let repository = WebSearchSettingsRepository(
            defaults: defaults,
            storageKey: "web-search-\(UUID().uuidString)"
        )

        repository.endpointURL = "http://remote.example/search"
        repository.isEnabled = true
        XCTAssertNil(repository.configuration)
        XCTAssertNotNil(repository.validationMessage)

        repository.endpointURL = "http://127.0.0.1:8080/search"
        XCTAssertNotNil(repository.configuration)
        XCTAssertNil(repository.validationMessage)

        repository.isEnabled = false
        XCTAssertNil(repository.configuration)
        XCTAssertNil(repository.validationMessage)
    }

    func testToolCallingApprovalIsScopedToConnectionAndModelAndPersists() throws {
        let defaults = try makeDefaults()
        let key = "tool-approval-\(UUID().uuidString)"
        let connectionA = UUID()
        let connectionB = UUID()
        let repository = ModelToolCallingApprovalRepository(defaults: defaults, storageKey: key)

        XCTAssertFalse(repository.isApproved(connectionID: connectionA, modelID: "model-a"))
        repository.setApproved(true, connectionID: connectionA, modelID: "model-a")

        XCTAssertTrue(repository.isApproved(connectionID: connectionA, modelID: "model-a"))
        XCTAssertFalse(repository.isApproved(connectionID: connectionA, modelID: "model-b"))
        XCTAssertFalse(repository.isApproved(connectionID: connectionB, modelID: "model-a"))

        let restored = ModelToolCallingApprovalRepository(defaults: defaults, storageKey: key)
        XCTAssertTrue(restored.isApproved(connectionID: connectionA, modelID: "model-a"))
        restored.setApproved(false, connectionID: connectionA, modelID: "model-a")
        XCTAssertFalse(restored.isApproved(connectionID: connectionA, modelID: "model-a"))
    }

    private func makeDefaults() throws -> UserDefaults {
        let suite = "SwiftUICloudDevTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        // Each test uses a fresh UUID suite, so no persistent-domain cleanup is needed.
        return defaults
    }
}

final class WebSearchEndpointDiagnosticTests: XCTestCase {
    func testDiagnosticsDoNotExposeArbitraryTransportErrorDetails() {
        let secret = "https://user:secret@example.com/private?token=hidden"
        let error = NSError(domain: "PrivateSearchEndpoint", code: 42,
                            userInfo: [NSLocalizedDescriptionKey: "Request to \(secret) failed"])
        let message = WebSearchEndpointDiagnostic.message(for: error)
        XCTAssertEqual(message, "Uç nokta yanıtı doğrulanamadı.")
        XCTAssertFalse(message.contains(secret))
        XCTAssertFalse(message.contains("PrivateSearchEndpoint"))
    }

    func testTimeoutAndHTTPStatusHaveStableSafeDiagnostics() {
        XCTAssertEqual(WebSearchEndpointDiagnostic.message(for: URLError(.timedOut)),
                       "Uç nokta zamanında yanıt vermedi.")
        XCTAssertEqual(WebSearchEndpointDiagnostic.message(for: WebSearchError.httpStatus(503)),
                       "Uç nokta HTTP 503 yanıtı verdi.")
    }

    func testCancellationDiagnosticIsStable() {
        XCTAssertEqual(WebSearchEndpointDiagnostic.message(for: CancellationError()), "Test iptal edildi.")
    }
}
