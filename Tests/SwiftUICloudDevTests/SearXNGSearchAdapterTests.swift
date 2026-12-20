import XCTest
@testable import SwiftUICloudDev

private struct StubWebSearchTransport: WebSearchTransport {
    let data: Data
    let statusCode: Int
    private(set) var capturedRequest: URLRequest?

    init(json: String, statusCode: Int = 200) {
        self.data = Data(json.utf8)
        self.statusCode = statusCode
        self.capturedRequest = nil
    }

    func send(_ request: URLRequest, maximumResponseBytes: Int) async throws -> (Data, HTTPURLResponse) {
        guard data.count <= maximumResponseBytes else {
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

final class SearXNGSearchAdapterTests: XCTestCase {
    func testBuildsSearXNGJSONRequestAndMapsResults() async throws {
        let transport = StubWebSearchTransport(json: """
        {
          "results": [
            {
              "title": "Swift Concurrency",
              "url": "https://developer.apple.com/documentation/swift/concurrency",
              "content": "Official documentation",
              "publishedDate": "2026-12-01"
            }
          ]
        }
        """)
        let configuration = try WebSearchConfiguration(
            baseURL: URL(string: "https://search.example/")!
        )
        let adapter = SearXNGSearchAdapter(configuration: configuration, transport: transport)

        let results = try await adapter.search("Swift concurrency")

        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results[0].title, "Swift Concurrency")
        XCTAssertEqual(results[0].url.absoluteString, "https://developer.apple.com/documentation/swift/concurrency")
        XCTAssertEqual(results[0].snippet, "Official documentation")
        XCTAssertEqual(results[0].publishedDate, "2026-12-01")
    }

    func testConfigurationRejectsInsecureRemoteAndCredentialURLs() {
        XCTAssertThrowsError(try WebSearchConfiguration(baseURL: URL(string: "http://search.example")!))
        XCTAssertThrowsError(try WebSearchConfiguration(baseURL: URL(string: "https://user:pass@search.example")!))
        XCTAssertThrowsError(try WebSearchConfiguration(baseURL: URL(string: "https://search.example/?token=secret")!))
        XCTAssertThrowsError(try WebSearchConfiguration(baseURL: URL(string: "file:///tmp/search")!))
        XCTAssertThrowsError(try WebSearchConfiguration(
            baseURL: URL(string: "https://search.example")!,
            maximumResults: 11
        ))
    }

    func testAllowsLoopbackHTTPForLocalSearXNG() throws {
        XCTAssertNoThrow(try WebSearchConfiguration(baseURL: URL(string: "http://127.0.0.1:8080")!))
        XCTAssertNoThrow(try WebSearchConfiguration(baseURL: URL(string: "http://localhost:8080")!))
    }

    func testRejectsEmptyOversizedAndControlCharacterQueries() async throws {
        let configuration = try WebSearchConfiguration(baseURL: URL(string: "https://search.example")!)
        let adapter = SearXNGSearchAdapter(
            configuration: configuration,
            transport: StubWebSearchTransport(json: #"{"results":[]}"#)
        )

        for query in ["   ", String(repeating: "x", count: SearXNGSearchAdapter.maximumQueryBytes + 1), "bad\nquery"] {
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
            {"title":"One","url":"https://one.example","content":"\(longSnippet)"},
            {"title":"Two","url":"https://two.example","content":"second"},
            {"title":"Invalid","url":"javascript:alert(1)","content":"ignored"}
          ]
        }
        """
        let configuration = try WebSearchConfiguration(
            baseURL: URL(string: "https://search.example")!,
            maximumResults: 2
        )
        let adapter = SearXNGSearchAdapter(
            configuration: configuration,
            transport: StubWebSearchTransport(json: json)
        )

        let results = try await adapter.search("test")

        XCTAssertEqual(results.count, 2)
        XCTAssertLessThanOrEqual(results[0].snippet.utf8.count, SearXNGSearchAdapter.maximumSnippetBytes)
        XCTAssertEqual(results[1].url.host, "two.example")
    }

    func testMapsHTTPAndMalformedJSONErrorsWithoutLeakingResponseBody() async throws {
        let configuration = try WebSearchConfiguration(baseURL: URL(string: "https://search.example")!)
        let failing = SearXNGSearchAdapter(
            configuration: configuration,
            transport: StubWebSearchTransport(json: #"{"error":"private backend detail"}"#, statusCode: 503)
        )
        do {
            _ = try await failing.search("test")
            XCTFail("Expected HTTP error")
        } catch {
            XCTAssertEqual(error as? WebSearchError, .httpStatus(503))
            XCTAssertFalse(String(describing: error).contains("private backend detail"))
        }

        let malformed = SearXNGSearchAdapter(
            configuration: configuration,
            transport: StubWebSearchTransport(json: #"{"unexpected":true}"#)
        )
        do {
            _ = try await malformed.search("test")
            XCTFail("Expected malformed response error")
        } catch {
            XCTAssertEqual(error as? WebSearchError, .invalidResponse)
        }
    }
}
