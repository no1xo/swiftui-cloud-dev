import SwiftUI
import UIKit

struct ContentView: View {
    private let model = AppModel()

    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("keepScreenAwake") private var keepScreenAwake = false

    var body: some View {
        VStack(spacing: 20) {
            Text(model.title)
                .font(.largeTitle)
                .fontWeight(.semibold)

            Text(model.subtitle)
                .foregroundStyle(.secondary)

            Divider()

            VStack(spacing: 10) {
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
                .multilineTextAlignment(.center)
            }
        }
        .padding()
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
