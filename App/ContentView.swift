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
                    dashboardHeader
                        .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
                        .listRowBackground(Color.clear)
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

                Section("Çalışma alanı") {
                    dashboardLink(
                        "Sohbet",
                        subtitle: "Yeni konuşma başlatın ve yanıtları yönetin",
                        symbol: "bubble.left.and.bubble.right.fill",
                        identifier: "dashboard.chat",
                        emphasis: true,
                        destination: ChatView(
                            providerRepository: providerRepository,
                            approvalCoordinator: toolApprovalCoordinator,
                            webSearchSettings: webSearchSettings,
                            toolCallingApprovals: toolCallingApprovals
                        )
                    )

                    dashboardLink(
                        "Sağlayıcı bağlantıları",
                        subtitle: "\(providerRepository.connections.count) kayıtlı bağlantı",
                        symbol: "point.3.connected.trianglepath.dotted",
                        identifier: "dashboard.providerConnections",
                        destination: ProviderConnectionsView(repository: providerRepository)
                    )
                }

                Section("Araçlar ve gizlilik") {
                    dashboardLink(
                        "Web araması",
                        subtitle: webSearchSettings.isEnabled ? "Etkinleştirildi" : "İsteğe bağlı · Varsayılan kapalı",
                        symbol: "magnifyingglass",
                        identifier: "dashboard.webSearch",
                        destination: WebSearchSettingsView(repository: webSearchSettings)
                    )

                    dashboardLink(
                        "Veri ve gizlilik",
                        subtitle: "Veri akışları ve cihazda saklananlar",
                        symbol: "hand.raised.fill",
                        identifier: "dashboard.privacyDataFlow",
                        destination: PrivacyDataFlowView(
                            providerRepository: providerRepository,
                            webSearchSettings: webSearchSettings
                        )
                    )

                    dashboardLink(
                        "Hata kayıtları",
                        subtitle: "Geçici tanılama olaylarını inceleyin",
                        symbol: "waveform.path.ecg",
                        identifier: "dashboard.diagnostics",
                        destination: DiagnosticsView()
                    )
                }

                Section("Uygulama") {
                    Button {
                        keepScreenAwake.toggle()
                        applyScreenAwakePreference()
                    } label: {
                        HStack(spacing: 12) {
                            dashboardIcon("sun.max.fill")
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Ekranı açık tut")
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(.primary)
                                Text("Uygulama ön plandayken otomatik kilidi yönetir")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 8)
                            Text(keepScreenAwake ? "Açık" : "Kapalı")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(keepScreenAwake ? Color.accentColor : Color.secondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(
                                    (keepScreenAwake ? Color.accentColor : Color.secondary)
                                        .opacity(0.12),
                                    in: Capsule()
                                )
                        }
                        .contentShape(Rectangle())
                        .frame(minHeight: 48)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Uygulama ön plandayken otomatik ekran kilidini açıp kapatır.")
                    .accessibilityIdentifier("dashboard.keepScreenAwake")
                }
            }
            .listStyle(.insetGrouped)
            .frame(maxWidth: 840)
            .frame(maxWidth: .infinity)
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

    private var dashboardHeader: some View {
        HStack(spacing: 14) {
            Image(systemName: "sparkles")
                .font(.system(size: 25, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 54, height: 54)
                .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 17))

            VStack(alignment: .leading, spacing: 4) {
                Text(model.title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.primary)
                Text(model.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("\(providerRepository.connections.count) sağlayıcı bağlantısı")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.accentColor)
                    .padding(.top, 2)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(
                colors: [
                    Color.accentColor.opacity(0.10),
                    Color.accentColor.opacity(0.035)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.accentColor.opacity(0.12), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("dashboard.header")
    }

    private func dashboardLink<Destination: View>(
        _ title: String,
        subtitle: String,
        symbol: String,
        identifier: String,
        emphasis: Bool = false,
        destination: Destination
    ) -> some View {
        NavigationLink {
            destination
        } label: {
            HStack(spacing: 12) {
                dashboardIcon(symbol)

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.body.weight(emphasis ? .semibold : .medium))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)
            }
            .frame(minHeight: 50)
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier(identifier)
    }

    private func dashboardIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(Color.accentColor)
            .frame(width: 40, height: 40)
            .background(Color.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 13))
            .accessibilityHidden(true)
    }

    private func applyScreenAwakePreference() {
        UIApplication.shared.isIdleTimerDisabled =
            scenePhase == .active && keepScreenAwake
    }
}

#Preview {
    ContentView()
}
