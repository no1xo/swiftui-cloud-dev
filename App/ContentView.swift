import SwiftUI
import UIKit

struct ContentView: View {
    private let model = AppModel()

    @Environment(\.scenePhase) private var scenePhase
    @State private var keepScreenAwake = false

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
                    UIApplication.shared.isIdleTimerDisabled = keepScreenAwake
                } label: {
                    Label(
                        keepScreenAwake ? "Ekranı açık tut: Açık" : "Ekranı açık tut: Kapalı",
                        systemImage: keepScreenAwake ? "lock.open.fill" : "lock.fill"
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)

                Text(
                    keepScreenAwake
                    ? "Otomatik ekran kilidi, bu uygulama açıkken devre dışı."
                    : "Ekran, iPhone'un normal otomatik kilit ayarına göre kapanabilir."
                )
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            }
        }
        .padding()
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = keepScreenAwake
        }
        .onChange(of: scenePhase) { _, phase in
            UIApplication.shared.isIdleTimerDisabled =
                phase == .active && keepScreenAwake
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }
}

#Preview {
    ContentView()
}
