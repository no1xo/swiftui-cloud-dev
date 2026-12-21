import SwiftUI

struct PrivacyDataFlowView: View {
    @ObservedObject var providerRepository: ProviderConnectionRepository

    var body: some View {
        List {
            Section {
                Text("Bu özet, uygulamanın mevcut sürümündeki veri akışlarını açıklar. Sağlayıcıların kendi saklama ve işleme uygulamalarını değiştirmez.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Sohbet ve bulut sağlayıcısı") {
                Label("Her gönderimden önce onay", systemImage: "checkmark.shield")
                    .font(.headline)
                Text("Göndermeden önce seçilen sağlayıcı ve model gösterilir. Onay verdiğinizde mesajınız, seçtiğiniz ekler ve isteğe eklenen konuşma bağlamı bu sağlayıcıya aktarılır.")
                Text("Sağlayıcıya aktarılan verilerin saklanması, kullanımı ve silinmesi sağlayıcının koşullarına ve hesap ayarlarına bağlıdır. Uygulama sağlayıcının sistemlerindeki verileri silemez.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Bu cihazda saklananlar") {
                Label("Konuşmalar ve ekler", systemImage: "internaldrive")
                    .font(.headline)
                Text("Konuşma kayıtları ve ek dosya verileri uygulamanın yerel SQLite deposunda tutulur. Arşiv dışa aktarma ve içe aktarma kullanıcı tarafından başlatılır; konuşma silme işlemi ayrıca onay ister.")

                Label("Sağlayıcı kimlik bilgileri", systemImage: "key.horizontal")
                    .font(.headline)
                Text("API anahtarları iOS Keychain içinde saklanır. Uygulama, istek sırasında gerekli kimlik doğrulama bilgisini seçtiğiniz sağlayıcıya gönderir.")
            }

            Section("Web araması") {
                Label("Kullanıcı tarafından yapılandırılır", systemImage: "magnifyingglass")
                    .font(.headline)
                Text("Web araması varsayılan olarak kapalıdır. Etkinleştirip bir uç nokta tanımlarsanız arama sorguları bu uç noktanın işletmecisine gönderilir. Uç noktanın günlük kaydı, saklama süresi ve veri paylaşımı uygulamanın kontrolünde değildir.")
            }

            Section("Veri akışını yönet") {
                NavigationLink {
                    ProviderConnectionsView(repository: providerRepository)
                } label: {
                    Label("Sağlayıcı bağlantılarını yönet", systemImage: "point.3.connected.trianglepath.dotted")
                }
                .accessibilityIdentifier("privacy.manageProviders")

                Text("Web araması ayarlarını Kontrol Paneli'ndeki Web araması bölümünden değiştirebilirsiniz.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section {
                Text("Bu teknik özet, KVKK aydınlatma metninin, gizlilik politikasının veya kullanım koşullarının yerine geçmez. Yayın öncesinde gerçek yayıncı bilgileri, sağlayıcı aktarım koşulları ve hukuk danışmanı tarafından incelenmiş metinler ayrıca sunulmalıdır.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Veri ve gizlilik")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("privacy.dataFlow")
    }
}
