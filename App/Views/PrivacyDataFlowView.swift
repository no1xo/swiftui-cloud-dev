import SwiftUI

struct PrivacyDataFlowView: View {
    @ObservedObject var providerRepository: ProviderConnectionRepository
    @ObservedObject var webSearchSettings: WebSearchSettingsRepository

    var body: some View {
        List {
            Section {
                Text("Bu özet, uygulamanın mevcut sürümündeki veri akışlarını açıklar. Sağlayıcıların kendi saklama ve işleme uygulamalarını değiştirmez.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Sohbet ve bulut sağlayıcısı") {
                Text("Bu sürümde sohbet çıkarımı seçtiğiniz bulut sağlayıcısı üzerinden yürütülür; cihaz üzerinde yerel model çıkarımı henüz sunulmaz.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Label("Her gönderimden önce onay", systemImage: "checkmark.shield.fill")
                    .font(.headline)
                    .foregroundStyle(Color.accentColor)
                Text("Göndermeden önce seçilen sağlayıcı, model ve hedef sunucunun adresi gösterilir. Onay verdiğinizde mesajınız, seçtiğiniz ekler ve isteğe eklenen konuşma bağlamı bu sağlayıcıya aktarılır.")
                Text("Sağlayıcıya aktarılan verilerin saklanması, kullanımı ve silinmesi sağlayıcının koşullarına ve hesap ayarlarına bağlıdır. Uygulama sağlayıcının sistemlerindeki verileri silemez.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text("Verinin işlendiği ülke veya bölge sağlayıcıya ve hesabınıza bağlıdır. Uygulama bu konumu doğrulamaz veya sağlayıcı tarafındaki uluslararası aktarımı yönetmez.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Bu cihazda saklananlar") {
                Label("Konuşmalar ve ekler", systemImage: "internaldrive.fill")
                    .font(.headline)
                    .foregroundStyle(Color.accentColor)
                Text("Konuşma kayıtları ve ek dosya verileri uygulamanın yerel SQLite deposunda tutulur. Dışa aktarılan JSON arşivi mesajları ve ekleri içerir; dosyanın kaydedildiği hedefin erişim ve saklama koşulları uygulama dışındadır. İçe aktarma kullanıcı tarafından başlatılır; konuşma silme işlemi ayrıca onay ister.")
                Text("Uygulama otomatik bir konuşma saklama süresi uygulamaz; silme işlemi kullanıcı tarafından başlatılır.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                Label("Sağlayıcı kimlik bilgileri", systemImage: "key.horizontal.fill")
                    .font(.headline)
                    .foregroundStyle(Color.accentColor)
                Text("API anahtarları iOS Keychain içinde saklanır. Uygulama, istek sırasında gerekli kimlik doğrulama bilgisini seçtiğiniz sağlayıcıya gönderir. Bağlantıyı kaldırdığınızda ilgili anahtar Keychain’den silinir.")
            }

            Section("Web araması") {
                Label("Kullanıcı tarafından yapılandırılır", systemImage: "magnifyingglass")
                    .font(.headline)
                    .foregroundStyle(Color.accentColor)
                Text("Web araması varsayılan olarak kapalıdır. Etkinleştirip bir uç nokta tanımlarsanız arama sorguları bu uç noktanın işletmecisine gönderilir. Uç noktanın günlük kaydı, saklama süresi ve veri paylaşımı uygulamanın kontrolünde değildir.")
            }

            Section("Veri akışını yönet") {
                NavigationLink {
                    ProviderConnectionsView(repository: providerRepository)
                } label: {
                    Label("Sağlayıcı bağlantılarını yönet", systemImage: "point.3.connected.trianglepath.dotted")
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityIdentifier("privacy.manageProviders")
                }

                NavigationLink {
                    WebSearchSettingsView(repository: webSearchSettings)
                } label: {
                    Label("Web araması ayarlarını yönet", systemImage: "magnifyingglass")
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityIdentifier("privacy.manageWebSearch")
                }

                Text("Konuşma ve ekleri silmek için Sohbet ekranındaki Arşiv menüsünü açıp “Bu konuşmayı ve eklerini sil” seçeneğini kullanın. Açılan onay penceresinde kalıcı silme işlemini ayrıca onaylayın.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section {
                Text("Bu teknik özet, KVKK aydınlatma metninin, gizlilik politikasının veya kullanım koşullarının yerine geçmez. Yayın öncesinde gerçek yayıncı bilgileri, sağlayıcı aktarım koşulları ve hukuk danışmanı tarafından incelenmiş metinler ayrıca sunulmalıdır.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .frame(maxWidth: 840)
        .frame(maxWidth: .infinity)
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Veri ve gizlilik")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("privacy.dataFlow")
    }
}
