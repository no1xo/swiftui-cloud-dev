import SwiftUI

struct WebSearchSettingsView: View {
    @ObservedObject var repository: WebSearchSettingsRepository
    @State private var isTestingEndpoint = false
    @State private var endpointTestMessage: String?
    @State private var endpointTestTask: Task<Void, Never>?
    @FocusState private var focusedField: InputField?

    private enum InputField: Hashable {
        case endpoint
        case queryParameter
    }

    var body: some View {
        Form {
            Section("Web araması") {
                Toggle("Web aramasını etkinleştir", isOn: $repository.isEnabled)
                    .accessibilityIdentifier("webSearch.enabled")

                TextField("HTTPS arama uç noktası", text: $repository.endpointURL)
                    .focused($focusedField, equals: .endpoint)
                    .submitLabel(.next)
                    .onSubmit { focusedField = .queryParameter }
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityLabel("HTTPS arama uç noktası")
                    .accessibilityHint("Uzak adresler HTTPS kullanmalıdır; URL içine kimlik bilgisi veya sorgu eklemeyin.")
                    .accessibilityIdentifier("webSearch.endpointURL")

                TextField("Sorgu parametresi", text: $repository.queryParameterName)
                    .focused($focusedField, equals: .queryParameter)
                    .submitLabel(.done)
                    .onSubmit { focusedField = nil }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityLabel("Sorgu parametresi")
                    .accessibilityIdentifier("webSearch.queryParameter")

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
                                .controlSize(.small)
                        } else {
                            Image(systemName: "checkmark.shield")
                        }
                        Text("Uç noktayı test et")
                    }
                }
                .buttonStyle(.bordered)
                .disabled(isTestingEndpoint || repository.validationMessage != nil || repository.configuration == nil)
                .frame(minHeight: 44, alignment: .leading)
                .accessibilityLabel("Uç noktayı test et")
                .accessibilityHint("Yapılandırılmış arama adresine örnek sorgu göndererek JSON yanıtını doğrular.")
                .accessibilityIdentifier("webSearch.testEndpoint")

                if let endpointTestMessage {
                    Text(endpointTestMessage)
                        .font(.footnote)
                        .foregroundStyle(endpointTestMessage.hasPrefix("Başarılı") ? Color.green : Color.secondary)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .accessibilityIdentifier("webSearchEndpointTestResult")
                }
            }

            Section("Uç nokta sözleşmesi") {
                Text("Uygulama, yapılandırılmış parametre adıyla GET isteği gönderir. JSON kök nesnesi results dizisi içermelidir; her öğede title (zorunlu metin) ve http/https url bulunur. snippet ile publishedDate veya published_date isteğe bağlı metin alanlarıdır.")
                    .font(.footnote)
                Text("Geçersiz URL içeren öğeler atlanır; metin ve sonuç sayısı sınırlandırılır. Yanıt en fazla 1 MiB olabilir, istek 15 saniyede zaman aşımına uğrar ve HTTP yönlendirmeleri reddedilir. Hatalı JSON kabul edilmez.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text("Uygulama herhangi bir arama sağlayıcısı seçmez. API anahtarı URL'ye eklenmemelidir; kimlik doğrulama gerektiren servisler için kendi güvenli aracı uç noktanızı kullanın.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityIdentifier("webSearch.settingsForm")
        .scrollContentBackground(.hidden)
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Web araması")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Bitti") {
                    focusedField = nil
                }
                .accessibilityIdentifier("webSearch.dismissKeyboard")
            }
        }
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
                endpointTestMessage = "Test başarısız: " + WebSearchEndpointDiagnostic.message(for: error)
            }
        }
    }
}
