import Foundation

enum WebSearchError: Error, Equatable {
    case invalidConfiguration
    case invalidQuery
    case responseTooLarge
    case invalidResponse
    case httpStatus(Int)
}

/// Generic HTTP JSON search endpoint. Remote endpoints must use HTTPS.
struct WebSearchConfiguration: Equatable, Sendable {
    let endpointURL: URL
    let queryParameterName: String
    let maximumResults: Int

    init(endpointURL: URL, queryParameterName: String = "q", maximumResults: Int = 5) throws {
        guard Self.isAllowed(endpointURL),
              Self.isValidParameterName(queryParameterName),
              (1...10).contains(maximumResults) else {
            throw WebSearchError.invalidConfiguration
        }
        self.endpointURL = endpointURL
        self.queryParameterName = queryParameterName
        self.maximumResults = maximumResults
    }

    private static func isAllowed(_ url: URL) -> Bool {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased(),
              let host = components.host?.lowercased(),
              !host.isEmpty,
              components.user == nil,
              components.password == nil,
              components.query == nil,
              components.fragment == nil,
              !url.absoluteString.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              }) else {
            return false
        }
        let isLoopback = host == "localhost" || host == "127.0.0.1" || host == "::1"
        guard scheme == "https" || (scheme == "http" && isLoopback) else {
            return false
        }
        if let port = components.port, !(1...65_535).contains(port) {
            return false
        }
        return true
    }

    private static func isValidParameterName(_ value: String) -> Bool {
        !value.isEmpty &&
        value.utf8.count <= 64 &&
        value.unicodeScalars.allSatisfy {
            CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_-")).contains($0)
        }
    }
}

struct WebSearchResult: Equatable, Sendable {
    let title: String
    let url: URL
    let snippet: String
    let publishedDate: String?
}

protocol WebSearchTransport: Sendable {
    func send(_ request: URLRequest, maximumResponseBytes: Int) async throws -> (Data, HTTPURLResponse)
}

private final class RejectWebSearchRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

struct URLSessionWebSearchTransport: WebSearchTransport {
    func send(_ request: URLRequest, maximumResponseBytes: Int) async throws -> (Data, HTTPURLResponse) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        let session = URLSession(configuration: configuration, delegate: RejectWebSearchRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw WebSearchError.invalidResponse
        }
        var data = Data()
        for try await byte in bytes {
            guard data.count < maximumResponseBytes else {
                throw WebSearchError.responseTooLarge
            }
            data.append(byte)
        }
        return (data, http)
    }
}

/// Demand-driven HTTP GET adapter. The endpoint returns JSON with a results array.
/// Each result contains title, url, snippet, and optional publishedDate.
struct HTTPJSONSearchAdapter: Sendable {
    static let maximumQueryBytes = 512
    static let maximumResponseBytes = 1 * 1_024 * 1_024
    static let maximumTitleBytes = 512
    static let maximumSnippetBytes = 1_200

    private let configuration: WebSearchConfiguration
    private let transport: any WebSearchTransport

    init(configuration: WebSearchConfiguration, transport: any WebSearchTransport = URLSessionWebSearchTransport()) {
        self.configuration = configuration
        self.transport = transport
    }

    func search(_ query: String) async throws -> [WebSearchResult] {
        let normalized = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty,
              normalized.utf8.count <= Self.maximumQueryBytes,
              !normalized.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              }) else {
            throw WebSearchError.invalidQuery
        }

        guard var components = URLComponents(url: configuration.endpointURL, resolvingAgainstBaseURL: false) else {
            throw WebSearchError.invalidConfiguration
        }
        components.queryItems = [URLQueryItem(name: configuration.queryParameterName, value: normalized)]
        guard let url = components.url else { throw WebSearchError.invalidConfiguration }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await transport.send(request, maximumResponseBytes: Self.maximumResponseBytes)
        guard (200...299).contains(response.statusCode) else {
            throw WebSearchError.httpStatus(response.statusCode)
        }
        guard data.count <= Self.maximumResponseBytes else {
            throw WebSearchError.responseTooLarge
        }

        let decoded: HTTPJSONSearchResponse
        do {
            decoded = try JSONDecoder().decode(HTTPJSONSearchResponse.self, from: data)
        } catch {
            throw WebSearchError.invalidResponse
        }

        return decoded.results.prefix(configuration.maximumResults).compactMap { item in
            guard let title = Self.boundedText(item.title, maximumBytes: Self.maximumTitleBytes),
                  let rawURL = item.url,
                  let url = URL(string: rawURL),
                  let scheme = url.scheme?.lowercased(),
                  (scheme == "https" || scheme == "http"),
                  url.host != nil else {
                return nil
            }
            let snippet = Self.boundedText(item.snippet ?? "", maximumBytes: Self.maximumSnippetBytes) ?? ""
            return WebSearchResult(title: title, url: url, snippet: snippet, publishedDate: item.publishedDate)
        }
    }

    private static func boundedText(_ value: String, maximumBytes: Int) -> String? {
        let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        var result = ""
        for character in cleaned {
            let candidate = result + String(character)
            guard candidate.utf8.count <= maximumBytes else { break }
            result = candidate
        }
        return result.isEmpty ? nil : result
    }
}

private struct HTTPJSONSearchResponse: Decodable {
    let results: [Item]

    struct Item: Decodable {
        let title: String
        let url: String?
        let snippet: String?
        let publishedDate: String?

        private enum CodingKeys: String, CodingKey {
            case title, url, snippet, publishedDate, published_date
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            title = try container.decode(String.self, forKey: .title)
            url = try container.decodeIfPresent(String.self, forKey: .url)
            snippet = try container.decodeIfPresent(String.self, forKey: .snippet)
            publishedDate = try container.decodeIfPresent(String.self, forKey: .publishedDate)
                ?? container.decodeIfPresent(String.self, forKey: .published_date)
        }
    }
}


/// A read-only, explicitly configured search tool for the app-owned tool registry.
/// The endpoint is supplied by the user; this adapter never chooses a remote service.
struct ConfiguredWebSearchTool: ToolExecuting {
    static let definition = ToolDefinition(
        name: "web_search",
        description: "Search the web using the user's configured search endpoint. Returns titles, source URLs, snippets, and publication dates when available.",
        inputSchema: .object([
            "type": .string("object"),
            "properties": .object([
                "query": .object([
                    "type": .string("string"),
                    "maxLength": .number(Double(HTTPJSONSearchAdapter.maximumQueryBytes))
                ])
            ]),
            "required": .array([.string("query")]),
            "additionalProperties": .bool(false)
        ]),
        capability: .readOnly
    )

    private let adapter: HTTPJSONSearchAdapter

    init(configuration: WebSearchConfiguration, transport: any WebSearchTransport = URLSessionWebSearchTransport()) {
        self.adapter = HTTPJSONSearchAdapter(configuration: configuration, transport: transport)
    }

    func execute(_ call: ToolCall) async throws -> ToolResult {
        guard call.name == Self.definition.name,
              case .object(let arguments) = call.arguments,
              case .string(let query)? = arguments["query"] else {
            return ToolResult(
                callID: call.callID,
                content: "Invalid web search arguments.",
                isError: true
            )
        }

        do {
            let results = try await adapter.search(query)
            let payload = WebSearchToolResponse(results: results.map {
                WebSearchToolResponse.Item(
                    title: $0.title,
                    url: $0.url.absoluteString,
                    snippet: $0.snippet,
                    publishedDate: $0.publishedDate
                )
            })
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(payload)
            let content = String(decoding: data, as: UTF8.self)
            guard content.utf8.count <= ToolSchemaValidator.maximumResultBytes else {
                return ToolResult(callID: call.callID, content: "Web search results exceeded the tool output limit.", isError: true)
            }
            return ToolResult(callID: call.callID, content: content, isError: false)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // Do not expose endpoint internals, response bodies, or transport details to the model.
            return ToolResult(callID: call.callID, content: "Web search failed.", isError: true)
        }
    }
}

private struct WebSearchToolResponse: Encodable {
    let results: [Item]

    struct Item: Encodable {
        let title: String
        let url: String
        let snippet: String
        let publishedDate: String?
    }
}
