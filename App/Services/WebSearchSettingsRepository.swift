import Combine
import Foundation

/// Persists the user's explicit web-search opt-in and their own JSON search endpoint.
@MainActor
final class WebSearchSettingsRepository: ObservableObject {
    private struct StoredSettings: Codable {
        let isEnabled: Bool
        let endpointURL: String
        let queryParameterName: String
    }

    @Published var isEnabled = false { didSet { persist() } }
    @Published var endpointURL = "" { didSet { persist() } }
    @Published var queryParameterName = "q" { didSet { persist() } }

    private let defaults: UserDefaults
    private let storageKey: String

    init(
        defaults: UserDefaults = .standard,
        storageKey: String = "webSearchSettings.v1"
    ) {
        self.defaults = defaults
        self.storageKey = storageKey

        guard let data = defaults.object(forKey: storageKey) as? Data,
              let stored = try? JSONDecoder().decode(StoredSettings.self, from: data) else {
            return
        }
        isEnabled = stored.isEnabled
        endpointURL = stored.endpointURL
        queryParameterName = stored.queryParameterName
    }

    /// A configuration exists only after opt-in and complete validation.
    var configuration: WebSearchConfiguration? {
        guard isEnabled,
              let url = URL(string: endpointURL.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return nil
        }
        return try? WebSearchConfiguration(
            endpointURL: url,
            queryParameterName: queryParameterName.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    var validationMessage: String? {
        guard isEnabled else { return nil }
        guard let url = URL(string: endpointURL.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return "Geçerli bir HTTPS arama uç noktası girin. HTTP yalnızca localhost/loopback için kullanılabilir."
        }
        do {
            _ = try WebSearchConfiguration(
                endpointURL: url,
                queryParameterName: queryParameterName.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            return nil
        } catch {
            return "Arama uç noktası veya sorgu parametresi geçersiz. Uzak adresler HTTPS kullanmalı; URL içinde kimlik bilgisi, sorgu veya fragment bulunmamalı."
        }
    }

    private func persist() {
        let stored = StoredSettings(
            isEnabled: isEnabled,
            endpointURL: endpointURL,
            queryParameterName: queryParameterName
        )
        guard let data = try? JSONEncoder().encode(stored) else { return }
        defaults.set(data, forKey: storageKey)
    }
}
