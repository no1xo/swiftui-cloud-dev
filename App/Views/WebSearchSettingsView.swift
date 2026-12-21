import SwiftUI

struct WebSearchSettingsView: View {
    @ObservedObject var repository: WebSearchSettingsRepository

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
    }
}
