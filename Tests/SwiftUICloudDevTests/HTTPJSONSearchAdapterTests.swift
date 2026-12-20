import XCTest
@testable import SwiftUICloudDev

private struct StubHTTPJSONSearchTransport: WebSearchTransport {
    let data: Data
    let statusCode: Int
    let responseTooLarge: Bool

    init(json: String, statusCode: Int = 200, responseTooLarge: Bool = false) {
        self.data = Data(json.utf8)
        self.statusCode = statusCode
        self.responseTooLarge = responseTooLarge
    }

    func send(_ request: URLRequest, maximumResponseBytes: Int) async throws -> (Data, HTTPURLResponse) {
        if responseTooLarge || data.count > maximumResponseBytes {
            throw WebSearchError.responseTooLarge
        }
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        return (data, response)
    }
}

final class HTTPJSONSearchAdapterTests: XCTestCase {
    func testMapsGenericJSONSearchResultsIncludingSnakeCaseDate() async throws {
        let transport = StubHTTPJSONSearchTransport(json: """
        {
          "results": [
            {
              "title": "Swift Concurrency",
              "url": "https://developer.apple.com/documentation/swift/concurrency",
              "snippet": "Official documentation",
              "published_date": "2026-12-01"
            }
          ]
        }
        """)
        let configuration = try WebSearchConfiguration(
            endpointURL: URL(string: "https://search.example/search")!
        )
        let adapter = HTTPJSONSearchAdapter(configuration: configuration, transport: transport)

        let results = try await adapter.search("Swift concurrency")

        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results[0].title, "Swift Concurrency")
        XCTAssertEqual(results[0].url.absoluteString, "https://developer.apple.com/documentation/swift/concurrency")
        XCTAssertEqual(results[0].snippet, "Official documentation")
        XCTAssertEqual(results[0].publishedDate, "2026-12-01")
    }

    func testConfigurationValidatesEndpointParameterAndResultLimit() {
        XCTAssertThrowsError(try WebSearchConfiguration(endpointURL: URL(string: "http://search.example")!))
        XCTAssertThrowsError(try WebSearchConfiguration(endpointURL: URL(string: "https://user:pass@search.example")!))
        XCTAssertThrowsError(try WebSearchConfiguration(endpointURL: URL(string: "https://search.example/?token=secret")!))
        XCTAssertThrowsError(try WebSearchConfiguration(endpointURL: URL(string: "file:///tmp/search")!))
        XCTAssertThrowsError(try WebSearchConfiguration(
            endpointURL: URL(string: "https://search.example/search")!,
            queryParameterName: "q&admin=true"
        ))
        XCTAssertThrowsError(try WebSearchConfiguration(
            endpointURL: URL(string: "https://search.example/search")!,
            maximumResults: 11
        ))
    }

    func testAllowsLoopbackHTTPForLocalSearchEndpoint() throws {
        XCTAssertNoThrow(try WebSearchConfiguration(endpointURL: URL(string: "http://127.0.0.1:8080/search")!))
        XCTAssertNoThrow(try WebSearchConfiguration(endpointURL: URL(string: "http://localhost:8080/search")!))
    }

    func testRejectsEmptyOversizedAndControlCharacterQueries() async throws {
        let configuration = try WebSearchConfiguration(endpointURL: URL(string: "https://search.example/search")!)
        let adapter = HTTPJSONSearchAdapter(
            configuration: configuration,
            transport: StubHTTPJSONSearchTransport(json: #"{"results":[]}"#)
        )

        for query in ["   ", String(repeating: "x", count: HTTPJSONSearchAdapter.maximumQueryBytes + 1), "bad\nquery"] {
            do {
                _ = try await adapter.search(query)
                XCTFail("Expected invalid query")
            } catch {
                XCTAssertEqual(error as? WebSearchError, .invalidQuery)
            }
        }
    }

    func testCapsResultCountAndSnippetBytesAndDropsInvalidURLs() async throws {
        let longSnippet = String(repeating: "s", count: 2_000)
        let json = """
        {
          "results": [
            {"title":"One","url":"https://one.example","snippet":"\(longSnippet)"},
            {"title":"Two","url":"https://two.example","snippet":"second"},
            {"title":"Invalid","url":"javascript:alert(1)","snippet":"ignored"}
          ]
        }
        """
        let configuration = try WebSearchConfiguration(
            endpointURL: URL(string: "https://search.example/search")!,
            maximumResults: 2
        )
        let adapter = HTTPJSONSearchAdapter(
            configuration: configuration,
            transport: StubHTTPJSONSearchTransport(json: json)
        )

        let results = try await adapter.search("test")

        XCTAssertEqual(results.count, 2)
        XCTAssertLessThanOrEqual(results[0].snippet.utf8.count, HTTPJSONSearchAdapter.maximumSnippetBytes)
        XCTAssertEqual(results[1].url.host, "two.example")
    }

    func testMapsHTTPAndMalformedJSONErrorsWithoutLeakingResponseBody() async throws {
        let configuration = try WebSearchConfiguration(endpointURL: URL(string: "https://search.example/search")!)
        let failing = HTTPJSONSearchAdapter(
            configuration: configuration,
            transport: StubHTTPJSONSearchTransport(json: #"{"error":"private backend detail"}"#, statusCode: 503)
        )
        do {
            _ = try await failing.search("test")
            XCTFail("Expected HTTP error")
        } catch {
            XCTAssertEqual(error as? WebSearchError, .httpStatus(503))
            XCTAssertFalse(String(describing: error).contains("private backend detail"))
        }

        let malformed = HTTPJSONSearchAdapter(
            configuration: configuration,
            transport: StubHTTPJSONSearchTransport(json: #"{"unexpected":true}"#)
        )
        do {
            _ = try await malformed.search("test")
            XCTFail("Expected malformed response error")
        } catch {
            XCTAssertEqual(error as? WebSearchError, .invalidResponse)
        }
    }
}
