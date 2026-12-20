import SwiftUI
import UIKit

struct ContentView: View {
    private let model = AppModel()

    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("keepScreenAwake") private var keepScreenAwake = false
    @StateObject private var providerRepository = ProviderConnectionRepository()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(model.title)
                            .font(.largeTitle)
                            .fontWeight(.semibold)

                        Text(model.subtitle)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                }

                Section("Uygulama") {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Ekran kilidi", systemImage: "sun.max")
                            .font(.headline)

                        Button {
                            keepScreenAwake.toggle()
                            applyScreenAwakePreference()
                        } label: {
                            Label(
                                keepScreenAwake ? "Ekranı açık tut: Açık" : "Ekranı açık tut: Kapalı",
                                systemImage: keepScreenAwake ? "sun.max.fill" : "sun.max"
                            )
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                        }
                        .buttonStyle(.borderedProminent)
                        .accessibilityHint("Uygulama ön plandayken otomatik ekran kilidini açıp kapatır.")

                        Text(
                            keepScreenAwake
                            ? "Açık: Uygulama ekrandayken otomatik kilit devre dışı. iPhone'u elle kilitlemek veya uygulamadan çıkmak bu ayarı aşabilir."
                            : "Kapalı: Ekran, iPhone'un otomatik kilit ayarına göre kapanabilir."
                        )
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }

                Section("Yapay zekâ bağlantıları") {
                    NavigationLink {
                        ProviderConnectionsView(repository: providerRepository)
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Sağlayıcı bağlantıları")
                                Text("\(providerRepository.connections.count) kayıtlı bağlantı")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "point.3.connected.trianglepath.dotted")
                        }
                    }
                }
            }
            .navigationTitle("Kontrol Paneli")
        }
        .onAppear {
            applyScreenAwakePreference()
        }
        .onChange(of: keepScreenAwake) { _, _ in
            applyScreenAwakePreference()
        }
        .onChange(of: scenePhase) { _, _ in
            applyScreenAwakePreference()
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    private func applyScreenAwakePreference() {
        UIApplication.shared.isIdleTimerDisabled =
            scenePhase == .active && keepScreenAwake
    }
}

#Preview {
    ContentView()
}
