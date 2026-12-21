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
    func testBuildsBoundedGETRequestWithEncodedQueryAndNoCredentials() async throws {
        let transport = CapturingWebSearchRequestTransport()
        let configuration = try WebSearchConfiguration(
            endpointURL: URL(string: "https://search.example/search")!,
            queryParameterName: "query"
        )
        let adapter = HTTPJSONSearchAdapter(configuration: configuration, transport: transport)

        _ = try await adapter.search("swift concurrency & safety")

        let capturedRequest = await transport.capturedRequest()
        let request = try XCTUnwrap(capturedRequest)
        let components = try XCTUnwrap(URLComponents(url: try XCTUnwrap(request.url), resolvingAgainstBaseURL: false))
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(components.queryItems?.first(where: { $0.name == "query" })?.value, "swift concurrency & safety")
        XCTAssertEqual(request.timeoutInterval, 15, accuracy: 0.001)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "application/json")
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
        XCTAssertNil(components.user)
        XCTAssertNil(components.password)
    }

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

    func testDropsCredentialBearingAndOversizedSourceURLsAndBoundsPublishedDate() async throws {
        let longDate = String(repeating: "d", count: HTTPJSONSearchAdapter.maximumPublishedDateBytes + 1)
        let longURL = "https://example.com/" + String(repeating: "p", count: HTTPJSONSearchAdapter.maximumURLBytes)
        let json = """
        {
          "results": [
            {"title":"Credential URL","url":"https://user:secret@example.com/path"},
            {"title":"Oversized URL","url":"\(longURL)"},
            {"title":"Control URL","url":"https://example.com/path\\nmalicious"},
            {"title":"Valid","url":"https://example.com/valid","publishedDate":"\(longDate)"}
          ]
        }
        """
        let configuration = try WebSearchConfiguration(endpointURL: URL(string: "https://search.example/search")!)
        let adapter = HTTPJSONSearchAdapter(
            configuration: configuration,
            transport: StubHTTPJSONSearchTransport(json: json)
        )

        let results = try await adapter.search("test")

        XCTAssertEqual(results.map(\.title), ["Valid"])
        XCTAssertLessThanOrEqual(
            results[0].publishedDate?.utf8.count ?? 0,
            HTTPJSONSearchAdapter.maximumPublishedDateBytes
        )
    }

    func testRejectsOversizedTransportResponse() async throws {
        let configuration = try WebSearchConfiguration(endpointURL: URL(string: "https://search.example/search")!)
        let adapter = HTTPJSONSearchAdapter(
            configuration: configuration,
            transport: StubHTTPJSONSearchTransport(json: #"{"results":[]}"#, responseTooLarge: true)
        )

        do {
            _ = try await adapter.search("test")
            XCTFail("Expected response size rejection")
        } catch {
            XCTAssertEqual(error as? WebSearchError, .responseTooLarge)
        }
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


private struct CancellingWebSearchTransport: WebSearchTransport {
    func send(_ request: URLRequest, maximumResponseBytes: Int) async throws -> (Data, HTTPURLResponse) {
        throw CancellationError()
    }
}

extension HTTPJSONSearchAdapterTests {
    func testConfiguredWebSearchToolIsReadOnlyAndHasStrictQuerySchema() {
        XCTAssertEqual(ConfiguredWebSearchTool.definition.name, "web_search")
        XCTAssertEqual(ConfiguredWebSearchTool.definition.capability, .readOnly)
        XCTAssertTrue(ConfiguredWebSearchTool.definition.isValid)

        let valid = ToolCall(
            callID: "search-1",
            name: "web_search",
            arguments: .object(["query": .string("Swift concurrency")])
        )
        XCTAssertNoThrow(try ToolSchemaValidator().validate(valid, against: ConfiguredWebSearchTool.definition))

        let extra = ToolCall(
            callID: "search-2",
            name: "web_search",
            arguments: .object(["query": .string("Swift"), "endpoint": .string("https://attacker.example")])
        )
        XCTAssertThrowsError(try ToolSchemaValidator().validate(extra, against: ConfiguredWebSearchTool.definition))
    }

    func testConfiguredWebSearchToolPreservesCallIDAndReturnsSourceMetadata() async throws {
        let transport = StubHTTPJSONSearchTransport(json: """
        {
          "results": [{
            "title": "Swift Concurrency",
            "url": "https://developer.apple.com/documentation/swift/concurrency",
            "snippet": "Official documentation",
            "published_date": "2026-12-01"
          }]
        }
        """)
        let configuration = try WebSearchConfiguration(
            endpointURL: URL(string: "https://search.example/search")!
        )
        let tool = ConfiguredWebSearchTool(configuration: configuration, transport: transport)
        let call = ToolCall(
            callID: "search-call-42",
            name: "web_search",
            arguments: .object(["query": .string("Swift concurrency")])
        )

        let result = try await tool.execute(call)

        XCTAssertEqual(result.callID, call.callID)
        XCTAssertFalse(result.isError)

        let payloadData = try XCTUnwrap(result.content.data(using: .utf8))
        let payload = try XCTUnwrap(
            JSONSerialization.jsonObject(with: payloadData) as? [String: Any]
        )
        let results = try XCTUnwrap(payload["results"] as? [[String: Any]])
        let firstResult = try XCTUnwrap(results.first)

        XCTAssertEqual(
            firstResult["url"] as? String,
            "https://developer.apple.com/documentation/swift/concurrency"
        )
        XCTAssertEqual(firstResult["snippet"] as? String, "Official documentation")
        XCTAssertEqual(firstResult["publishedDate"] as? String, "2026-12-01")
        XCTAssertLessThanOrEqual(result.content.utf8.count, ToolSchemaValidator.maximumResultBytes)
    }

    func testConfiguredWebSearchToolPropagatesCancellation() async throws {
        let configuration = try WebSearchConfiguration(
            endpointURL: URL(string: "https://search.example/search")!
        )
        let tool = ConfiguredWebSearchTool(
            configuration: configuration,
            transport: CancellingWebSearchTransport()
        )
        let call = ToolCall(
            callID: "search-call-cancelled",
            name: "web_search",
            arguments: .object(["query": .string("Swift concurrency")])
        )

        do {
            _ = try await tool.execute(call)
            XCTFail("Cancellation must not be converted into a normal tool error.")
        } catch is CancellationError {
            // Expected: cancellation must propagate to ChatRuntime.
        }
    }

    func testConfiguredWebSearchToolReturnsSanitizedErrorWithoutLeakingBackendDetails() async throws {
        let transport = StubHTTPJSONSearchTransport(
            json: #"{"error":"private backend token"}"#,
            statusCode: 503
        )
        let configuration = try WebSearchConfiguration(
            endpointURL: URL(string: "https://private-search.example/search")!
        )
        let tool = ConfiguredWebSearchTool(configuration: configuration, transport: transport)
        let call = ToolCall(
            callID: "search-call-error",
            name: "web_search",
            arguments: .object(["query": .string("test")])
        )

        let result = try await tool.execute(call)

        XCTAssertEqual(result.callID, call.callID)
        XCTAssertTrue(result.isError)
        XCTAssertEqual(result.content, "Web search failed.")
        XCTAssertFalse(result.content.contains("private-search.example"))
        XCTAssertFalse(result.content.contains("private backend token"))
    }
}


private actor CapturingWebSearchRequestTransport: WebSearchTransport {
    private var request: URLRequest?

    func send(_ request: URLRequest, maximumResponseBytes: Int) async throws -> (Data, HTTPURLResponse) {
        self.request = request
        let response = HTTPURLResponse(
            url: try XCTUnwrap(request.url),
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        return (Data(#"{ "results": [] }"#.utf8), response)
    }

    func capturedRequest() -> URLRequest? {
        request
    }
}


extension HTTPJSONSearchAdapterTests {
    func testRedirectDelegateRejectsRedirectInsteadOfForwardingRequest() throws {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let originalURL = try XCTUnwrap(URL(string: "https://search.example/search"))
        let redirectedURL = try XCTUnwrap(URL(string: "https://other.example/collect"))
        let task = session.dataTask(with: originalURL)
        let response = try XCTUnwrap(HTTPURLResponse(
            url: originalURL, statusCode: 302, httpVersion: "HTTP/1.1",
            headerFields: ["Location": redirectedURL.absoluteString]
        ))
        let delegate = RejectWebSearchRedirects()
        var acceptedRedirect: URLRequest?
        delegate.urlSession(session, task: task, willPerformHTTPRedirection: response,
                            newRequest: URLRequest(url: redirectedURL)) { acceptedRedirect = $0 }
        XCTAssertNil(acceptedRedirect, "Search transport must reject redirects.")
    }
}
