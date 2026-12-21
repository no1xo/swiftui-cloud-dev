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
