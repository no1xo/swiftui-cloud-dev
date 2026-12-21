import SwiftUI

struct WebSearchSettingsView: View {
    @ObservedObject var repository: WebSearchSettingsRepository
    @State private var isTestingEndpoint = false
    @State private var endpointTestMessage: String?
    @State private var endpointTestTask: Task<Void, Never>?

    var body: some View {
        Form {
            Section("Web araması") {
                Toggle("Web aramasını etkinleştir", isOn: $repository.isEnabled)

                TextField("HTTPS arama uç noktası", text: $repository.endpointURL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                TextField("Sorgu parametresi", text: $repository.queryParameterName)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                if let message = repository.validationMessage {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }

                Button {
                    testEndpoint()
                } label: {
                    HStack {
                        if isTestingEndpoint {
                            ProgressView()
                        }
                        Text("Uç noktayı test et")
                    }
                }
                .disabled(isTestingEndpoint || repository.validationMessage != nil || repository.configuration == nil)

                if let endpointTestMessage {
                    Text(endpointTestMessage)
                        .font(.footnote)
                        .foregroundStyle(endpointTestMessage.hasPrefix("Başarılı") ? .green : .secondary)
                        .accessibilityIdentifier("webSearchEndpointTestResult")
                }
            }

            Section("Uç nokta sözleşmesi") {
                Text("Uygulama, girilen adrese GET isteği gönderir ve JSON yanıtında results dizisi bekler. Her sonuç title, url, snippet ve isteğe bağlı publishedDate alanlarını içerebilir.")
                    .font(.footnote)
                Text("Uygulama herhangi bir arama sağlayıcısı seçmez. API anahtarı URL'ye eklenmemelidir; kimlik doğrulama gerektiren servisler için kendi güvenli aracı uç noktanızı kullanın.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Web araması")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear {
            endpointTestTask?.cancel()
            endpointTestTask = nil
            isTestingEndpoint = false
        }
    }

    @MainActor
    private func testEndpoint() {
        guard let configuration = repository.configuration else { return }
        isTestingEndpoint = true
        endpointTestMessage = nil

        endpointTestTask?.cancel()
        endpointTestTask = Task { @MainActor in
            defer {
                if !Task.isCancelled {
                    isTestingEndpoint = false
                    endpointTestTask = nil
                }
            }
            do {
                let results = try await HTTPJSONSearchAdapter(configuration: configuration)
                    .search("swift")
                guard !Task.isCancelled else { return }
                endpointTestMessage = "Başarılı: uç nokta geçerli JSON yanıtı verdi; \(results.count) sonuç ayrıştırıldı."
            } catch is CancellationError {
                guard !Task.isCancelled else { return }
                endpointTestMessage = "Test iptal edildi."
            } catch {
                guard !Task.isCancelled else { return }
                endpointTestMessage = "Test başarısız: uç nokta yanıtı doğrulanamadı (\(error.localizedDescription))."
            }
        }
    }
}
