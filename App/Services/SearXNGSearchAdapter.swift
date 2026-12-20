import Foundation

enum WebSearchError: Error, Equatable {
    case invalidConfiguration
    case invalidQuery
    case responseTooLarge
    case invalidResponse
    case httpStatus(Int)
}

/// A user-configured SearXNG-compatible endpoint. Remote endpoints must use HTTPS.
struct WebSearchConfiguration: Equatable, Sendable {
    let baseURL: URL
    let maximumResults: Int

    init(baseURL: URL, maximumResults: Int = 5) throws {
        guard Self.isAllowed(baseURL),
              (1...10).contains(maximumResults) else {
            throw WebSearchError.invalidConfiguration
        }
        self.baseURL = baseURL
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

/// Demand-driven SearXNG JSON search. No page crawling or result URL fetching.
struct SearXNGSearchAdapter: Sendable {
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

        let endpoint = configuration.baseURL.appendingPathComponent("search")
        guard var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else {
            throw WebSearchError.invalidConfiguration
        }
        components.queryItems = [
            URLQueryItem(name: "q", value: normalized),
            URLQueryItem(name: "format", value: "json")
        ]
        guard let url = components.url else { throw WebSearchError.invalidConfiguration }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await transport.send(
            request,
            maximumResponseBytes: Self.maximumResponseBytes
        )
        guard (200...299).contains(response.statusCode) else {
            throw WebSearchError.httpStatus(response.statusCode)
        }
        guard data.count <= Self.maximumResponseBytes else {
            throw WebSearchError.responseTooLarge
        }

        let decoded: SearXNGResponse
        do {
            decoded = try JSONDecoder().decode(SearXNGResponse.self, from: data)
        } catch {
            throw WebSearchError.invalidResponse
        }

        return decoded.results.prefix(configuration.maximumResults).compactMap { item in
            guard let title = Self.boundedText(item.title ?? "", maximumBytes: Self.maximumTitleBytes),
                  let rawURL = item.url,
                  let url = URL(string: rawURL),
                  let scheme = url.scheme?.lowercased(),
                  (scheme == "https" || scheme == "http"),
                  url.host != nil else {
                return nil
            }
            let snippet = Self.boundedText(item.content ?? "", maximumBytes: Self.maximumSnippetBytes) ?? ""
            return WebSearchResult(
                title: title,
                url: url,
                snippet: snippet,
                publishedDate: item.publishedDate
            )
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

private struct SearXNGResponse: Decodable {
    let results: [Item]

    struct Item: Decodable {
        let title: String?
        let url: String?
        let content: String?
        let publishedDate: String?
    }
}
