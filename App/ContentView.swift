import SwiftUI
import UIKit

private enum WorkspaceSection: String, CaseIterable, Hashable, Identifiable {
    case dashboard
    case chat
    case providers
    case webSearch
    case privacy
    case diagnostics

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: "Kontrol Paneli"
        case .chat: "Sohbet"
        case .providers: "Sağlayıcılar"
        case .webSearch: "Web araması"
        case .privacy: "Veri ve gizlilik"
        case .diagnostics: "Hata kayıtları"
        }
    }

    var symbol: String {
        switch self {
        case .dashboard: "square.grid.2x2"
        case .chat: "bubble.left.and.bubble.right.fill"
        case .providers: "point.3.connected.trianglepath.dotted"
        case .webSearch: "magnifyingglass"
        case .privacy: "hand.raised.fill"
        case .diagnostics: "waveform.path.ecg"
        }
    }
}

@MainActor
struct ContentView: View {
    private let model = AppModel()

    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("keepScreenAwake") private var keepScreenAwake = false
    @State private var selectedSection: WorkspaceSection? = .dashboard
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
        NavigationSplitView {
            List(selection: $selectedSection) {
                Section("Çalışma alanı") {
                    sidebarItem(.dashboard)
                    sidebarItem(.chat)
                }

                Section("Yönetim") {
                    sidebarItem(.providers)
                    sidebarItem(.webSearch)
                    sidebarItem(.privacy)
                    sidebarItem(.diagnostics)
                }
            }
            .listStyle(.sidebar)
            .navigationTitle("Çalışma alanı")
            .accessibilityIdentifier("workspace.sidebar")
        } detail: {
            NavigationStack {
                detailContent
                    .navigationTitle(selectedSection?.title ?? "Kontrol Paneli")
                    .navigationBarTitleDisplayMode(.inline)
            }
            .accessibilityIdentifier("workspace.detail")
        }
        .navigationSplitViewStyle(.balanced)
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

    @ViewBuilder
    private var detailContent: some View {
        switch selectedSection ?? .dashboard {
        case .dashboard:
            dashboard
        case .chat:
            ChatView(
                providerRepository: providerRepository,
                approvalCoordinator: toolApprovalCoordinator,
                webSearchSettings: webSearchSettings,
                toolCallingApprovals: toolCallingApprovals
            )
        case .providers:
            ProviderConnectionsView(repository: providerRepository)
        case .webSearch:
            WebSearchSettingsView(repository: webSearchSettings)
        case .privacy:
            PrivacyDataFlowView(
                providerRepository: providerRepository,
                webSearchSettings: webSearchSettings
            )
        case .diagnostics:
            DiagnosticsView()
        }
    }

    private var dashboard: some View {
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
                    symbol: WorkspaceSection.chat.symbol,
                    identifier: "dashboard.chat",
                    emphasis: true,
                    section: .chat
                )
                dashboardLink(
                    "Sağlayıcı bağlantıları",
                    subtitle: "\(providerRepository.connections.count) kayıtlı bağlantı",
                    symbol: WorkspaceSection.providers.symbol,
                    identifier: "dashboard.providerConnections",
                    section: .providers
                )
            }

            Section("Araçlar ve gizlilik") {
                dashboardLink(
                    "Web araması",
                    subtitle: webSearchSettings.isEnabled ? "Etkinleştirildi" : "İsteğe bağlı · Varsayılan kapalı",
                    symbol: WorkspaceSection.webSearch.symbol,
                    identifier: "dashboard.webSearch",
                    section: .webSearch
                )
                dashboardLink(
                    "Veri ve gizlilik",
                    subtitle: "Veri akışları ve cihazda saklananlar",
                    symbol: WorkspaceSection.privacy.symbol,
                    identifier: "dashboard.privacyDataFlow",
                    section: .privacy
                )
                dashboardLink(
                    "Hata kayıtları",
                    subtitle: "Geçici tanılama olaylarını inceleyin",
                    symbol: WorkspaceSection.diagnostics.symbol,
                    identifier: "dashboard.diagnostics",
                    section: .diagnostics
                )
            }

            Section("Uygulama") {
                Toggle(isOn: $keepScreenAwake) {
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
                    }
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
                }
                .tint(.accentColor)
                .accessibilityHint("Uygulama ön plandayken otomatik ekran kilidini açıp kapatır.")
                .accessibilityIdentifier("dashboard.keepScreenAwake")
            }
        }
        .listStyle(.insetGrouped)
        .frame(maxWidth: 840)
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("dashboard.content")
    }

    private func sidebarItem(_ section: WorkspaceSection) -> some View {
        Label(section.title, systemImage: section.symbol)
            .tag(section)
            .accessibilityIdentifier("workspace.section.\(section.rawValue)")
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

    private func dashboardLink(
        _ title: String,
        subtitle: String,
        symbol: String,
        identifier: String,
        emphasis: Bool = false,
        section: WorkspaceSection
    ) -> some View {
        Button {
            selectedSection = section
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
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .frame(minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
