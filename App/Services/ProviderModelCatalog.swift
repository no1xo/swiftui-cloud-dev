import Foundation

enum ProviderAPIError: Error, Equatable, LocalizedError {
    case invalidConfiguration(String)
    case credentialUnavailable
    case invalidResponse
    case httpStatus(Int)
    case decodingFailure
    case responseTooLarge

    var errorDescription: String? {
        switch self {
        case .invalidConfiguration(let reason):
            return reason
        case .credentialUnavailable:
            return "API anahtarı Keychain'den okunamadı. Bağlantıyı yeniden ekleyin."
        case .invalidResponse:
            return "Sağlayıcı geçerli bir HTTP yanıtı döndürmedi."
        case .httpStatus(let status):
            return "Sağlayıcı isteği HTTP \(status) hatasıyla reddetti."
        case .decodingFailure:
            return "Sağlayıcı yanıtı desteklenen model listesi biçiminde değil."
        case .responseTooLarge:
            return "Sağlayıcı yanıtı güvenli boyut sınırını aşıyor."
        }
    }
}

final class RejectingRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        // API credentials must never be forwarded to a redirect target.
        completionHandler(nil)
    }
}

struct ProviderModelCatalog {
    static let maximumResponseBytes = 5 * 1024 * 1024

    private let credentialStore: any CredentialStoring
    private let session: URLSession

    init(
        credentialStore: any CredentialStoring = KeychainCredentialStore(),
        session: URLSession? = nil
    ) {
        self.credentialStore = credentialStore
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.urlCache = nil
            configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
            configuration.httpCookieStorage = nil
            self.session = URLSession(
                configuration: configuration,
                delegate: RejectingRedirectDelegate(),
                delegateQueue: nil
            )
        }
    }

    func fetchModels(for connection: ProviderConnection) async throws -> [ModelEndpoint] {
        guard connection.isReadyForRequests else {
            throw ProviderAPIError.invalidConfiguration(
                connection.isEnabled ? "Bağlantı ayarları veya API anahtarı eksik." : "Bağlantı devre dışı."
            )
        }

        guard let reference = connection.credentialReference,
              let apiKey = try? credentialStore.read(reference: reference) else {
            throw ProviderAPIError.credentialUnavailable
        }

        var request = try makeRequest(for: connection, apiKey: apiKey)
        request.timeoutInterval = 30

        let (data, response) = try await boundedData(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw ProviderAPIError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw ProviderAPIError.httpStatus(httpResponse.statusCode)
        }

        do {
            let identifiers = try decodeModelIdentifiers(data, provider: connection.provider)
            return identifiers.map { item in
                ModelEndpoint(
                    connectionID: connection.id,
                    modelID: item.0,
                    displayName: item.1,
                    apiProtocol: connection.provider.defaultModelProtocol
                )
            }
        } catch let error as ProviderAPIError {
            throw error
        } catch {
            throw ProviderAPIError.decodingFailure
        }
    }

    private func boundedData(for request: URLRequest) async throws -> (Data, URLResponse) {
        let (bytes, response) = try await session.bytes(for: request)
        var data = Data()
        if response.expectedContentLength > Int64(Self.maximumResponseBytes) {
            throw ProviderAPIError.responseTooLarge
        }

        do {
            for try await byte in bytes {
                guard data.count < Self.maximumResponseBytes else {
                    throw ProviderAPIError.responseTooLarge
                }
                data.append(byte)
            }
        } catch let error as ProviderAPIError {
            throw error
        }
        return (data, response)
    }

    private func makeRequest(for connection: ProviderConnection, apiKey: String) throws -> URLRequest {
        guard let baseURL = connection.baseURL,
              var components = URLComponents(string: baseURL),
              let scheme = components.scheme,
              let host = components.host else {
            throw ProviderAPIError.invalidConfiguration("Sağlayıcı Base URL adresi geçersiz.")
        }

        let isLoopback = host == "localhost" || host == "127.0.0.1" || host == "::1"
        guard scheme.lowercased() == "https" || (scheme.lowercased() == "http" && isLoopback) else {
            throw ProviderAPIError.invalidConfiguration("Uzak sağlayıcı bağlantıları HTTPS kullanmalıdır.")
        }

        let existingPath = components.path.hasSuffix("/")
            ? String(components.path.dropLast())
            : components.path
        components.path = existingPath + "/models"
        guard let url = components.url else {
            throw ProviderAPIError.invalidConfiguration("Model listesi adresi oluşturulamadı.")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        switch connection.provider {
        case .openAI, .openAICompatible:
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        case .gemini:
            request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        case .claude:
            request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        case .local:
            throw ProviderAPIError.invalidConfiguration("Yerel inference bağlantısı bu katalog üzerinden sorgulanamaz.")
        }

        return request
    }

    private func decodeModelIdentifiers(
        _ data: Data,
        provider: AIProvider
    ) throws -> [(String, String)] {
        switch provider {
        case .openAI, .openAICompatible:
            let response = try JSONDecoder().decode(OpenAIModelList.self, from: data)
            return response.data.map { ($0.id, $0.id) }
        case .claude:
            let response = try JSONDecoder().decode(ClaudeModelList.self, from: data)
            return response.data.map { ($0.id, $0.displayName ?? $0.id) }
        case .gemini:
            let response = try JSONDecoder().decode(GeminiModelList.self, from: data)
            return response.models.map { model in
                let identifier = model.name.hasPrefix("models/")
                    ? String(model.name.dropFirst("models/".count))
                    : model.name
                return (identifier, model.displayName ?? identifier)
            }
        case .local:
            throw ProviderAPIError.invalidConfiguration("Yerel model kataloğu henüz uygulanmadı.")
        }
    }
}

private extension AIProvider {
    var defaultModelProtocol: ModelAPIProtocol {
        switch self {
        case .openAI, .openAICompatible: return .openAIChatCompletions
        case .gemini: return .geminiGenerateContent
        case .claude: return .anthropicMessages
        case .local: return .localInference
        }
    }
}

private struct OpenAIModelList: Decodable {
    struct Item: Decodable {
        let id: String
    }
    let data: [Item]
}

private struct ClaudeModelList: Decodable {
    struct Item: Decodable {
        let id: String
        let displayName: String?
        enum CodingKeys: String, CodingKey {
            case id
            case displayName = "display_name"
        }
    }
    let data: [Item]
}

private struct GeminiModelList: Decodable {
    struct Item: Decodable {
        let name: String
        let displayName: String?
        enum CodingKeys: String, CodingKey {
            case name
            case displayName = "displayName"
        }
    }
    let models: [Item]
}
