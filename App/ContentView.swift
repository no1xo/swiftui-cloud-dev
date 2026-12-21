import SwiftUI
import UIKit

@MainActor
struct ContentView: View {
    private let model = AppModel()

    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("keepScreenAwake") private var keepScreenAwake = false
    @StateObject private var providerRepository = ProviderConnectionRepository()
    @StateObject private var toolApprovalCoordinator: ToolApprovalCoordinator
    @StateObject private var webSearchSettings = WebSearchSettingsRepository()
    @StateObject private var toolCallingApprovals = ModelToolCallingApprovalRepository()

    init(approvalCoordinator: ToolApprovalCoordinator? = nil) {
        _toolApprovalCoordinator = StateObject(
            wrappedValue: approvalCoordinator ?? ToolApprovalCoordinator()
        )
    }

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
                        .accessibilityIdentifier("dashboard.keepScreenAwake")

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

                if let pendingApproval = toolApprovalCoordinator.pending {
                    Section {
                        ToolApprovalPromptView(
                            prepared: pendingApproval,
                            onApprove: {
                                toolApprovalCoordinator.resolve(
                                    callID: pendingApproval.call.callID,
                                    approved: true
                                )
                            },
                            onDeny: {
                                toolApprovalCoordinator.resolve(
                                    callID: pendingApproval.call.callID,
                                    approved: false
                                )
                            }
                        )
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                    }
                }

                Section("Yapay zekâ") {
                    NavigationLink {
                        ChatView(
                            providerRepository: providerRepository,
                            approvalCoordinator: toolApprovalCoordinator,
                            webSearchSettings: webSearchSettings,
                            toolCallingApprovals: toolCallingApprovals
                        )
                    } label: {
                        Label("Sohbet", systemImage: "bubble.left.and.bubble.right")
                            .accessibilityIdentifier("dashboard.chat")
                    }

                    NavigationLink {
                        WebSearchSettingsView(repository: webSearchSettings)
                    } label: {
                        Label("Web araması", systemImage: "magnifyingglass")
                            .accessibilityIdentifier("dashboard.webSearch")
                    }

                    NavigationLink {
                        PrivacyDataFlowView(providerRepository: providerRepository, webSearchSettings: webSearchSettings)
                    } label: {
                        Label("Veri ve gizlilik", systemImage: "hand.raised")
                            .accessibilityIdentifier("dashboard.privacyDataFlow")
                    }

                    NavigationLink {
                        DiagnosticsView()
                    } label: {
                        Label("Hata kayıtları", systemImage: "ladybug")
                            .accessibilityIdentifier("dashboard.diagnostics")
                    }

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
                        .accessibilityIdentifier("dashboard.providerConnections")
                    }
                }
            }
            .navigationTitle("Kontrol Paneli")
        }
        .onAppear {
            applyScreenAwakePreference()
            DiagnosticLogStore.shared.record(.appLaunched)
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
