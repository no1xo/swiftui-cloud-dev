import Foundation
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct ChatView: View {
    @ObservedObject var providerRepository: ProviderConnectionRepository
    @ObservedObject var approvalCoordinator: ToolApprovalCoordinator
    @ObservedObject var webSearchSettings: WebSearchSettingsRepository
    @ObservedObject var toolCallingApprovals: ModelToolCallingApprovalRepository

    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("activeConversationID.v1") private var activeConversationID = UUID().uuidString
    @State private var selectedConnectionID: UUID?
    @State private var selectedModelID: String?
    @State private var models: [ModelEndpoint] = []
    @State private var messages: [ConversationMessage] = []
    @State private var isNearChatBottom = true
    @State private var previousChatScrollMetrics: ChatScrollMetrics?
    @State private var draft = ""
    @State private var isLoadingModels = false
    @State private var modelRefreshRequestID = UUID()
    @State private var isSending = false
    @State private var isConfigurationExpanded = false
    @State private var activeSendTask: Task<Void, Never>?
    @State private var errorMessage: String?
    @State private var latestUsage: InferenceUsage?
    @State private var archiveDocument = ConversationArchiveDocument(data: Data())
    @State private var isExportingArchive = false
    @State private var isImportingArchive = false
    @State private var pendingArchiveImport: Data?
    @State private var draftAttachments: [ChatAttachment] = []
    @State private var pendingCloudSend: PendingCloudSend?
    @State private var isConfirmingConversationDeletion = false
    @State private var isShowingHistory = false
    @State private var conversationSummaries: [ConversationSummary] = []
    @State private var historySearchText = ""
    @FocusState private var isComposerFocused: Bool

    private let credentialStore = KeychainCredentialStore()
    private let conversations = SQLiteConversationRepository(
        databaseURL: Self.conversationDatabaseURL(),
        legacyArchiveURL: Self.conversationArchiveURL()
    )
    private let resources = IOSResourceMonitor()
    @ObservedObject private var endpointMetadata = ModelEndpointMetadataRepository.shared

    private var selectedConnection: ProviderConnection? {
        providerRepository.connections.first { $0.id == selectedConnectionID }
    }

    private var selectedModel: ModelEndpoint? {
        models.first(where: { $0.modelID == selectedModelID })
    }

    private var filteredConversationSummaries: [ConversationSummary] {
        let query = historySearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return conversationSummaries }
        return conversationSummaries.filter { $0.title.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(spacing: 0) {
            configurationPanel

            Divider()

            if messages.isEmpty {
                VStack(spacing: 16) {
                    ContentUnavailableView(
                        "Sohbet başlatın",
                        systemImage: "bubble.left.and.bubble.right",
                        description: Text("Bir OpenAI veya OpenAI uyumlu bağlantı ve model seçerek mesaj gönderin.")
                    )
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            isConfigurationExpanded = true
                        }
                    } label: {
                        Label("Bağlantı ve model seç", systemImage: "slider.horizontal.3")
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityHint("Bulut bağlantısı ve model ayarlarını açar.")
                    .accessibilityIdentifier("chat.emptyState.configure")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(24)
            } else {
                ScrollViewReader { proxy in
                    GeometryReader { viewport in
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 16) {
                                ForEach(messages) { message in
                                    messageBubble(message)
                                }
                                Color.clear
                                    .frame(height: 1)
                                    .id("chat.bottomAnchor")
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 24)
                            .frame(maxWidth: 920)
                            .frame(maxWidth: .infinity)
                            .background {
                                GeometryReader { content in
                                    Color.clear.preference(
                                        key: ChatScrollMetricsPreferenceKey.self,
                                        value: ChatScrollMetrics(
                                            contentHeight: content.size.height,
                                            contentMinY: content.frame(in: .named("chat.scroll")).minY,
                                            viewportHeight: viewport.size.height
                                        )
                                    )
                                }
                            }
                        }
                        .coordinateSpace(name: "chat.scroll")
                        .onPreferenceChange(ChatScrollMetricsPreferenceKey.self) { metrics in
                            if let previous = previousChatScrollMetrics,
                               metrics.preservesBottomProximity(from: previous) {
                                // Content grew while the viewport stayed at the same offset.
                                // Preserve the user's prior bottom-following intent.
                            } else {
                                isNearChatBottom = metrics.isNearBottom
                            }
                            previousChatScrollMetrics = metrics
                        }
                        .onAppear {
                            isNearChatBottom = true
                            proxy.scrollTo("chat.bottomAnchor", anchor: .bottom)
                        }
                        .onChange(of: messages.count) { _, _ in
                            guard isNearChatBottom else { return }
                            withAnimation(.easeOut(duration: 0.2)) {
                                proxy.scrollTo("chat.bottomAnchor", anchor: .bottom)
                            }
                        }
                        .onChange(of: messages.last?.content) { _, _ in
                            // Stream updates are coalesced; follow only when the user was
                            // already near the bottom before the content changed.
                            guard isNearChatBottom else { return }
                            proxy.scrollTo("chat.bottomAnchor", anchor: .bottom)
                        }
                    }
                }
            }

            if let latestUsage {
                HStack {
                    Spacer()
                    Text("Son istek: \(latestUsage.inputTokens ?? 0) giriş · \(latestUsage.outputTokens ?? 0) çıkış tokenı")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal)
                .padding(.bottom, 4)
            }

            composer
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Sohbet")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: Binding(
            get: { approvalCoordinator.pending != nil },
            set: { isPresented in
                if !isPresented {
                    approvalCoordinator.denyPendingRequest()
                }
            }
        )) {
            if let prepared = approvalCoordinator.pending {
                ToolApprovalPromptView(
                    prepared: prepared,
                    onApprove: {
                        approvalCoordinator.resolve(callID: prepared.call.callID, approved: true)
                    },
                    onDeny: {
                        approvalCoordinator.resolve(callID: prepared.call.callID, approved: false)
                    }
                )
                .presentationDetents([.medium, .large])
                .interactiveDismissDisabled(true)
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    Task { await refreshConversationSummaries() }
                    isShowingHistory = true
                } label: {
                    Label("Geçmiş", systemImage: "sidebar.left")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .disabled(isSending)
                .accessibilityIdentifier("chat.history")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        prepareArchiveExport()
                    } label: {
                        Label("Konuşmaları dışa aktar", systemImage: "square.and.arrow.up")
                            .accessibilityIdentifier("chat.exportArchive")
                    }
                    Button {
                        isImportingArchive = true
                    } label: {
                        Label("Arşivden içe aktar", systemImage: "square.and.arrow.down")
                            .accessibilityIdentifier("chat.importArchive")
                    }
                    Button(role: .destructive) {
                        isConfirmingConversationDeletion = true
                    } label: {
                        Label("Bu konuşmayı ve eklerini sil", systemImage: "trash")
                            .accessibilityIdentifier("chat.deleteConversation")
                    }
                    .disabled(isSending || pendingCloudSend != nil || isImportingArchive || isExportingArchive)
                } label: {
                    Label("Arşiv", systemImage: "archivebox")
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityIdentifier("chat.archiveMenu")
                }
                .disabled(isSending || isExportingArchive || isImportingArchive)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    startNewConversation()
                } label: {
                    Label("Yeni sohbet", systemImage: "square.and.pencil")
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityIdentifier("chat.newConversation")
                }
                .disabled(isSending)
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Bitti") {
                    isComposerFocused = false
                }
                .accessibilityIdentifier("chat.dismissKeyboard")
            }
        }
        .sheet(isPresented: $isShowingHistory) {
            conversationHistorySheet
        }
        .fileExporter(
            isPresented: $isExportingArchive,
            document: archiveDocument,
            contentType: .json,
            defaultFilename: "swiftui-cloud-dev-conversations",
            onCompletion: { result in
                if case .failure(let error) = result,
                   (error as NSError).code != NSUserCancelledError {
                    errorMessage = "Arşiv dışa aktarılamadı: \(UserFacingErrorMessage.message(for: error, fallback: "İşlem tamamlanamadı. Ayrıntılar gizlilik nedeniyle gösterilmedi."))"
                }
            }
        )
        .fileImporter(
            isPresented: $isImportingArchive,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false,
            onCompletion: handleArchiveImportSelection
        )
        .confirmationDialog(
            "Bulut sağlayıcısına gönderim",
            isPresented: Binding(
                get: { pendingCloudSend != nil },
                set: { if !$0 { pendingCloudSend = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Buluta gönder") {
                confirmCloudTransmission()
            }
            Button("İptal", role: .cancel) {
                pendingCloudSend = nil
            }
        } message: {
            if let pendingCloudSend {
                Text("Mesajınız, seçilen ekler ve konuşmanın sağlayıcıya gönderilen bağlamı, \(pendingCloudSend.connection.name) bağlantısı üzerinden \(pendingCloudSend.connection.provider.displayName) bulut hizmetine (\(pendingCloudSend.connection.endpointOrigin)), \(pendingCloudSend.model.displayName) modeline gönderilecek. Devam etmek için açık onayınız gerekir.")
            }
        }
        .confirmationDialog(
            "Konuşma ve ekleri silinsin mi?",
            isPresented: $isConfirmingConversationDeletion,
            titleVisibility: .visible
        ) {
            Button("Konuşmayı ve ekleri kalıcı olarak sil", role: .destructive) {
                deleteCurrentConversation()
            }
            Button("İptal", role: .cancel) {}
        } message: {
            Text("Bu konuşmanın mesajları ve SQLite içinde saklanan ek dosyaları cihazdan silinecek. Kurtarma yedeği bu silme işlemiyle geçersiz kılınır.")
        }
        .confirmationDialog(
            "Arşiv içe aktarılsın mı?",
            isPresented: Binding(
                get: { pendingArchiveImport != nil },
                set: { if !$0 { pendingArchiveImport = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Mevcut konuşmaları değiştir", role: .destructive) {
                confirmArchiveImport()
            }
            Button("İptal", role: .cancel) {
                pendingArchiveImport = nil
            }        } message: {
            Text("Arşiv doğrulandıktan sonra mevcut tüm konuşmaların yerini alacak. Bu işlem geri alınamaz.")
        }
        .task {
            await loadConversation()
            await refreshConversationSummaries()
            await refreshModels()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                cancelActiveSend()
            }
        }
        .onDisappear {
            cancelActiveSend()
        }
        .onChange(of: selectedConnectionID) { _, _ in
            selectedModelID = nil
            models = []
            Task { await refreshModels() }
        }
        .onChange(of: endpointMetadata.endpoints) { _, endpoints in
            guard let connection = selectedConnection else { return }
            let refreshed = endpoints.filter {
                $0.connectionID == connection.id && $0.apiProtocol == .openAIChatCompletions
            }
            models = refreshed
            if !refreshed.contains(where: { $0.modelID == selectedModelID }) {
                selectedModelID = refreshed.first?.modelID
            }
        }
        .alert("Sohbet işlemi başarısız", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("Tamam", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "Bilinmeyen hata.")
        }
    }

    private var conversationHistorySheet: some View {
        NavigationStack {
            Group {
                if filteredConversationSummaries.isEmpty {
                    ContentUnavailableView(
                        historySearchText.isEmpty ? "Henüz konuşma yok" : "Sonuç bulunamadı",
                        systemImage: historySearchText.isEmpty ? "bubble.left.and.bubble.right" : "magnifyingglass",
                        description: Text(historySearchText.isEmpty
                            ? "Gönderdiğiniz ve cihazda saklanan konuşmalar burada görünür."
                            : "Başlığı farklı bir ifadeyle arayın.")
                    )
                } else {
                    List {
                        ForEach(filteredConversationSummaries) { summary in
                            Button { openConversation(summary) } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "bubble.left")
                                        .font(.system(size: 17, weight: .medium))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 36, height: 36)
                                        .background(Color.accentColor.opacity(0.09), in: RoundedRectangle(cornerRadius: 11))
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(summary.title).font(.body.weight(.medium)).foregroundStyle(.primary).lineLimit(2)
                                        HStack(spacing: 8) {
                                            Text(summary.updatedAt, style: .relative)
                                            Text("·")
                                            Text("\(summary.messageCount) mesaj")
                                        }.font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 0)
                                    if summary.id.uuidString == activeConversationID {
                                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                                    }
                                }.contentShape(Rectangle()).frame(minHeight: 54)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("chat.history.\(summary.id.uuidString)")
                        }
                    }.listStyle(.plain)
                }
            }
            .navigationTitle("Konuşma geçmişi")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $historySearchText, prompt: "Konuşmalarda ara")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { startNewConversation(); isShowingHistory = false } label: {
                        Label("Yeni sohbet", systemImage: "square.and.pencil")
                    }.accessibilityIdentifier("chat.history.newConversation")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Bitti") { isShowingHistory = false }.accessibilityIdentifier("chat.history.dismiss")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func refreshConversationSummaries() async {
        do { conversationSummaries = try await conversations.summaries() }
        catch { errorMessage = "Konuşma geçmişi okunamadı: \(UserFacingErrorMessage.message(for: error, fallback: "İşlem tamamlanamadı. Ayrıntılar gizlilik nedeniyle gösterilmedi."))" }
    }

    private func openConversation(_ summary: ConversationSummary) {
        guard !isSending else { return }
        activeConversationID = summary.id.uuidString
        messages = []
        draft = ""
        draftAttachments = []
        pendingCloudSend = nil
        latestUsage = nil
        isShowingHistory = false
        Task { await loadConversation() }
    }
    private var configurationPanel: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.snappy(duration: 0.2)) {
                    isConfigurationExpanded.toggle()
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: selectedConnection == nil ? "cloud.slash.fill" : "cloud.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 40, height: 40)
                        .background(
                            Color.accentColor.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 13, style: .continuous)
                        )
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Bağlantı ve model")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(configurationSummary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: isConfigurationExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 36, height: 36)
                        .background(Color.primary.opacity(0.05), in: Circle())
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("chat.configurationToggle")
            .accessibilityLabel(isConfigurationExpanded ? "Bağlantı ve model ayarlarını gizle" : "Bağlantı ve model ayarlarını göster")
            .accessibilityHint("Seçili bulut bağlantısını ve modelini değiştirir.")

            if isConfigurationExpanded {
                configurationControls
            }
        }
        .frame(maxWidth: 920)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    private var configurationSummary: String {
        guard let connection = selectedConnection else {
            return providerRepository.connections.isEmpty
                ? "Önce sağlayıcı bağlantısı ekleyin"
                : "Bir bulut bağlantısı seçin"
        }
        guard let model = selectedModel else {
            return "\(connection.name) · Model seçilmedi"
        }
        return "\(connection.name) · \(model.displayName)"
    }

    private var configurationControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            if providerRepository.connections.isEmpty {
                Text("Önce Ayarlar > Sağlayıcı bağlantıları bölümünden OpenAI bağlantısı ekleyin.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Picker("Bağlantı", selection: $selectedConnectionID) {
                    Text("Bağlantı seçin").tag(Optional<UUID>.none)
                    ForEach(providerRepository.connections.filter {
                        $0.isReadyForRequests && ($0.provider == .openAI || $0.provider == .openAICompatible)
                    }) { connection in
                        Text(connection.name).tag(Optional(connection.id))
                    }
                }
                .disabled(isSending)
                .accessibilityLabel("Bulut sağlayıcı bağlantısı")
                .accessibilityHint("Mesajınızın gönderileceği bulut bağlantısını seçin.")
                .accessibilityIdentifier("chat.connectionPicker")

                if let connection = selectedConnection, let model = selectedModel {
                    Label(
                        "Bulut hedefi: \(connection.provider.displayName) · \(model.displayName)",
                        systemImage: "cloud"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    Text("Mesaj, ekler ve gönderilen konuşma bağlamı bulut sağlayıcısına aktarılır. Her gönderim öncesinde onay istenir.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text("Hedef sunucu: \(connection.endpointOrigin)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("chat.cloudDestination")
                }

                HStack {
                    Picker("Model", selection: $selectedModelID) {
                        Text("Model seçin").tag(Optional<String>.none)
                        ForEach(models) { model in
                            Text(model.displayName).tag(Optional(model.modelID))
                        }
                    }
                    .disabled(isSending || models.isEmpty)
                    .accessibilityLabel("Bulut modeli")
                    .accessibilityHint("Seçili bağlantıda kullanılacak modeli belirler.")
                    .accessibilityIdentifier("chat.modelPicker")

                    Button {
                        Task { await refreshModels() }
                    } label: {
                        Group {
                            if isLoadingModels {
                                ProgressView()
                            } else {
                                Image(systemName: "arrow.clockwise")
                            }
                        }
                        .frame(minWidth: 44, minHeight: 44)
                    }
                    .disabled(isLoadingModels || isSending || selectedConnection == nil)
                    .accessibilityLabel("Modelleri yenile")
                    .accessibilityIdentifier("chat.refreshModels")
                }

                if let model = selectedModel, !model.inferenceCapabilities.streaming.isSupported {
                    Text("Bu model için akış desteği doğrulanmadı. Sağlayıcı ayarlarında yalnızca açıkça doğruladığınız yetenekleri etkinleştirin.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let model = models.first(where: { $0.modelID == selectedModelID }),
                   let connection = selectedConnection {
                    Toggle(isOn: Binding(
                        get: {
                            toolCallingApprovals.isApproved(
                                connectionID: connection.id,
                                modelID: model.modelID
                            )
                        },
                        set: { approved in
                            toolCallingApprovals.setApproved(
                                approved,
                                connectionID: connection.id,
                                modelID: model.modelID
                            )
                        }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Bu modelde araç çağırmayı onaylıyorum")
                                .font(.subheadline)
                            Text("Yalnızca bu bağlantı ve model için geçerlidir.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .disabled(isSending || !model.inferenceCapabilities.toolCalling.isSupported)
                    .accessibilityLabel("Araç çağırma izni: \(connection.name), \(model.displayName)")
                    .accessibilityHint("Bu izin yalnızca seçili bağlantı ve model için geçerlidir.")
                    .accessibilityIdentifier("chat.toolCallingApproval")
                    if !model.inferenceCapabilities.toolCalling.isSupported {
                        Text("Araç çağırma desteği doğrulanmadı; kullanıcı onayı tek başına sağlayıcı yeteneğini etkinleştirmez.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            AttachmentPickerView(
                attachments: $draftAttachments,
                isDisabled: isSending || pendingCloudSend != nil
            )
            HStack(alignment: .bottom, spacing: 10) {
                TextField("Mesajınızı yazın…", text: $draft, axis: .vertical)
                    .focused($isComposerFocused)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .textFieldStyle(.plain)
                    .lineLimit(1...6)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .frame(minHeight: 48)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .disabled(isSending || pendingCloudSend != nil)
                    .accessibilityLabel("Mesaj")
                    .accessibilityHint("Bulut sağlayıcısına göndermek için mesajınızı yazın.")
                    .accessibilityValue(Text(draft))
                    .accessibilityIdentifier("chat.messageComposer")

                if isSending {
                    Button(role: .destructive, action: cancelActiveSend) {
                        Label("Durdur", systemImage: "stop.fill")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel("Yanıt üretimini durdur")
                    .accessibilityHint("Etkin isteği iptal eder.")
                    .accessibilityIdentifier("chat.cancelSend")
                } else {
                    Button(action: sendMessage) {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.title2)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .disabled(pendingCloudSend != nil
                              || (draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && draftAttachments.isEmpty)
                              || selectedConnection?.isReadyForRequests != true || selectedModel?.inferenceCapabilities.streaming.isSupported != true)
                    .accessibilityLabel("Mesajı gönder")
                    .accessibilityHint("Gönderimden önce bulut sağlayıcısına aktarılacak içerik için onay istenir.")
                    .accessibilityIdentifier("chat.sendMessage")
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .frame(maxWidth: 920)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    private func messageBubble(_ message: ConversationMessage) -> some View {
        HStack {
            if message.role == .assistant { Spacer(minLength: 28) }
            VStack(alignment: .leading, spacing: 4) {
                Text(message.role == .user ? "Siz" : "Asistan")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(message.content.isEmpty ? "…" : message.content)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ForEach(message.attachments) { attachment in
                    Label(attachment.fileName, systemImage: "paperclip")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: 720, alignment: .leading)
            .background(
                message.role == .user
                    ? Color.accentColor.opacity(0.13)
                    : Color(uiColor: .secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 20, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.primary.opacity(message.role == .user ? 0.04 : 0.06), lineWidth: 1)
            }
            if message.role == .user { Spacer(minLength: 28) }
        }
    }

    private func loadConversation() async {
        guard let id = UUID(uuidString: activeConversationID) else { return }
        do {
            if let conversation = try await conversations.conversation(id: id) {
                messages = conversation.messages            }
        } catch {
            errorMessage = "Sohbet geçmişi okunamadı: \(UserFacingErrorMessage.message(for: error, fallback: "İşlem tamamlanamadı. Ayrıntılar gizlilik nedeniyle gösterilmedi."))"
        }
    }

    private func refreshModels() async {
        let requestID = UUID()
        modelRefreshRequestID = requestID

        guard let connection = selectedConnection else {
            isLoadingModels = false
            if selectedConnectionID == nil {
                let first = providerRepository.connections.first {
                    $0.isReadyForRequests && ($0.provider == .openAI || $0.provider == .openAICompatible)
                }
                selectedConnectionID = first?.id
            }
            return
        }

        isLoadingModels = true
        defer {
            if modelRefreshRequestID == requestID {
                isLoadingModels = false
            }
        }

        do {
            let discovered = try await ProviderModelCatalog(credentialStore: credentialStore)
                .fetchModels(for: connection)
            let fetched = try endpointMetadata.mergeDiscovered(discovered)

            // A slower response for a previously selected connection must not
            // overwrite the model list belonging to the current selection.
            guard modelRefreshRequestID == requestID,
                  selectedConnectionID == connection.id else { return }

            models = fetched.filter { $0.apiProtocol == .openAIChatCompletions }
            if !models.contains(where: { $0.modelID == selectedModelID }) {
                selectedModelID = models.first?.modelID
            }
            if models.isEmpty {
                errorMessage = "Bu bağlantı için Chat Completions protokolünü kullanan bir model bulunamadı."
            }
        } catch {
            guard modelRefreshRequestID == requestID,
                  selectedConnectionID == connection.id else { return }
            models = []
            selectedModelID = nil
            DiagnosticLogStore.shared.record(.modelRefreshFailed)
            errorMessage = UserFacingErrorMessage.message(for: error, fallback: "İşlem tamamlanamadı. Ayrıntılar gizlilik nedeniyle gösterilmedi.")
        }
    }

    private func sendMessage() {
        guard !isSending, pendingCloudSend == nil,
              let connection = selectedConnection,
              connection.isReadyForRequests,
              let model = selectedModel,
              model.inferenceCapabilities.streaming.isSupported else { return }
        let prompt = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty || !draftAttachments.isEmpty else { return }

        pendingCloudSend = PendingCloudSend(
            prompt: prompt,
            attachments: draftAttachments,
            connection: connection,
            model: model
        )
    }

    private func confirmCloudTransmission() {
        guard let pending = pendingCloudSend,
              pending.matches(currentConnection: selectedConnection, currentModel: selectedModel) else {
            pendingCloudSend = nil
            errorMessage = "Bulut bağlantısı artık kullanılabilir değil. Yeniden seçip deneyin."
            return
        }
        pendingCloudSend = nil
        guard draft.trimmingCharacters(in: .whitespacesAndNewlines) == pending.prompt,
              draftAttachments == pending.attachments else {
            errorMessage = "Mesaj veya ekler onaydan sonra değişti. Lütfen yeniden gönderin."
            return
        }
        performSendMessage(
            prompt: pending.prompt,
            attachments: pending.attachments,
            connection: pending.connection,
            model: pending.model
        )
    }

    private func performSendMessage(
        prompt: String,
        attachments: [ChatAttachment],
        connection: ProviderConnection,
        model: ModelEndpoint
    ) {
        guard !isSending else { return }
        guard prompt.utf8.count <= SendMessageCommand.maximumPromptBytes else {
            errorMessage = "Mesaj izin verilen boyut sınırını aşıyor."
            return
        }
        do {
            try AttachmentCompatibility.validate(attachments, for: model.modalityCapabilities)
        } catch {
            errorMessage = UserFacingErrorMessage.message(for: error, fallback: "İşlem tamamlanamadı. Ayrıntılar gizlilik nedeniyle gösterilmedi.")
            return
        }

        draft = ""
        draftAttachments = []
        latestUsage = nil
        let userMessage = ConversationMessage(
            role: .user,
            content: prompt,
            attachments: attachments
        )
        let assistantID = UUID()
        messages.append(userMessage)
        messages.append(ConversationMessage(id: assistantID, role: .assistant, content: ""))
        isSending = true

        let conversationID = UUID(uuidString: activeConversationID) ?? UUID()
        let sendTask = Task {
            defer {
                isSending = false
                activeSendTask = nil
            }
            do {
                let searchConfiguration = webSearchSettings.configuration
                let searchExecutor = searchConfiguration.map {
                    ConfiguredWebSearchTool(configuration: $0)
                }
                let dependencies = try AppCompositionRoot.makeOpenAIChatDependencies(
                    connection: connection,
                    model: model,
                    credentialStore: credentialStore,
                    conversations: conversations,
                    resources: resources,
                    approvalCoordinator: approvalCoordinator,
                    toolCallingApproved: toolCallingApprovals.isApproved(
                        connectionID: connection.id,
                        modelID: model.modelID
                    ),
                    webSearchConfiguration: searchConfiguration,
                    webSearchToolExecutor: searchExecutor
                )
                let command = SendMessageCommand(
                    conversationID: conversationID,
                    prompt: prompt,
                    model: .remote(
                        connectionID: connection.id,
                        provider: connection.provider,
                        modelID: model.modelID
                    ),
                    configuration: .defaults,
                    attachments: attachments,
                    modalityCapabilities: model.modalityCapabilities
                )

                let streamPump = AssistantStreamPump { delta in
                    appendAssistantDelta(delta, id: assistantID)
                }
                streamPump.start()
                defer { streamPump.finish() }

                for try await event in dependencies.sendMessage.send(command) {
                    switch event {
                    case .textDelta(let delta):
                        streamPump.append(delta)
                    case .usage(let usage):
                        latestUsage = usage
                    case .completed(let message):
                        streamPump.finish()
                        replaceAssistantMessage(message, id: assistantID)
                    case .toolApprovalRequired:
                        // Approval is surfaced through ToolApprovalCoordinator.
                        break
                    }
                }
                await refreshConversationSummaries()
            } catch is CancellationError {
                if let index = messages.firstIndex(where: { $0.id == assistantID }) {
                    messages.remove(at: index)
                }
            } catch {
                if let index = messages.firstIndex(where: { $0.id == assistantID }) {
                    messages.remove(at: index)
                }
                DiagnosticLogStore.shared.record(.chatRequestFailed)
                errorMessage = UserFacingErrorMessage.message(for: error, fallback: "İşlem tamamlanamadı. Ayrıntılar gizlilik nedeniyle gösterilmedi.")
            }
        }
        activeSendTask = sendTask
    }

    private func cancelActiveSend() {
        activeSendTask?.cancel()
        activeSendTask = nil
    }

    private func appendAssistantDelta(_ delta: String, id: UUID) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        let current = messages[index]
        messages[index] = ConversationMessage(
            id: current.id,
            role: .assistant,
            content: current.content + delta,
            createdAt: current.createdAt
        )
    }

    private func replaceAssistantMessage(_ message: ConversationMessage, id: UUID) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[index] = message
    }

    private func prepareArchiveExport() {
        Task {
            do {
                archiveDocument = ConversationArchiveDocument(
                    data: try await conversations.exportArchive()
                )
                isExportingArchive = true
            } catch {
                errorMessage = "Konuşmalar dışa aktarılamadı: \(UserFacingErrorMessage.message(for: error, fallback: "İşlem tamamlanamadı. Ayrıntılar gizlilik nedeniyle gösterilmedi."))"            }
        }
    }

    private func handleArchiveImportSelection(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            do {
                pendingArchiveImport = try SecurityScopedFileAccess.withAccess(
                    to: url,
                    startAccessing: { $0.startAccessingSecurityScopedResource() },
                    stopAccessing: { $0.stopAccessingSecurityScopedResource() }
                ) {
                    do {
                        return try BoundedFileReader.read(
                            from: url,
                            maximumBytes: ConversationArchiveCodec.maximumArchiveBytes
                        )
                    } catch BoundedFileReadError.exceededLimit {
                        throw SQLiteConversationRepositoryError.archiveTooLarge
                    }
                }
            } catch {
                errorMessage = "Arşiv dosyası okunamadı: \(UserFacingErrorMessage.message(for: error, fallback: "İşlem tamamlanamadı. Ayrıntılar gizlilik nedeniyle gösterilmedi."))"
            }
        case .failure(let error):
            if (error as NSError).code != NSUserCancelledError {
                errorMessage = "Arşiv seçilemedi: \(UserFacingErrorMessage.message(for: error, fallback: "İşlem tamamlanamadı. Ayrıntılar gizlilik nedeniyle gösterilmedi."))"
            }
        }
    }

    private func confirmArchiveImport() {
        guard let archive = pendingArchiveImport else { return }
        pendingArchiveImport = nil
        Task {
            do {
                try await conversations.importArchive(archive, replacingExisting: true)
                let summaries = try await conversations.summaries()
                conversationSummaries = summaries
                activeConversationID = summaries.first?.id.uuidString ?? UUID().uuidString
                messages = []
                draft = ""
                draftAttachments = []
                pendingCloudSend = nil
                latestUsage = nil
                if let id = UUID(uuidString: activeConversationID),
                   let conversation = try await conversations.conversation(id: id) {
                    messages = conversation.messages
                }
            } catch {
                errorMessage = "Arşiv içe aktarılamadı: \(UserFacingErrorMessage.message(for: error, fallback: "İşlem tamamlanamadı. Ayrıntılar gizlilik nedeniyle gösterilmedi."))"
            }
        }
    }

    private func deleteCurrentConversation() {
        guard !isSending, pendingCloudSend == nil,
              let conversationID = UUID(uuidString: activeConversationID) else { return }
        Task {
            do {
                try await conversations.deleteConversation(id: conversationID)
                await refreshConversationSummaries()
                activeConversationID = UUID().uuidString
                messages = []
                draft = ""
                draftAttachments = []
                latestUsage = nil
                errorMessage = nil
            } catch {
                errorMessage = "Konuşma ve ekleri silinemedi: \(UserFacingErrorMessage.message(for: error, fallback: "İşlem tamamlanamadı. Ayrıntılar gizlilik nedeniyle gösterilmedi."))"
            }
        }
    }

    private func startNewConversation() {
        activeConversationID = UUID().uuidString
        messages = []
        draft = ""
        draftAttachments = []
        pendingCloudSend = nil
        latestUsage = nil
        errorMessage = nil
    }

    private static func conversationDatabaseURL() -> URL {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return root.appendingPathComponent("SwiftUICloudDev", isDirectory: true)
            .appendingPathComponent("conversations.sqlite")
    }

    private static func conversationArchiveURL() -> URL {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return root.appendingPathComponent("SwiftUICloudDev", isDirectory: true)
            .appendingPathComponent("conversations-v1.json")
    }
}

private struct ConversationArchiveDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }

    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct PendingCloudSend: Equatable {
    let prompt: String
    let attachments: [ChatAttachment]
    let connection: ProviderConnection
    let model: ModelEndpoint

    func matches(currentConnection: ProviderConnection?, currentModel: ModelEndpoint?) -> Bool {
        guard let currentConnection, let currentModel else { return false }
        return currentConnection == connection
            && currentConnection.isReadyForRequests
            && currentModel == model
    }
}