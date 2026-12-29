import SwiftUI

struct ProviderConnectionsView: View {
    @ObservedObject var repository: ProviderConnectionRepository
    @ObservedObject private var endpointMetadata = ModelEndpointMetadataRepository.shared
    @State private var isPresentingAddConnection = false
    @State private var errorMessage: String?
    @State private var pendingDeletionIDs: [UUID] = []
    @State private var pendingDeletionNames: [String] = []
    @State private var isConfirmingConnectionDeletion = false

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: "point.3.connected.trianglepath.dotted")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 48, height: 48)
                        .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(repository.connections.count) bağlantı")
                            .font(.headline)
                        Text("\(repository.connections.filter(\.isEnabled).count) etkin · API anahtarları Keychain’de")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 6)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("providers.summary")
            }
            if repository.connections.isEmpty {
                ContentUnavailableView(
                    "Henüz bağlantı yok",
                    systemImage: "key.horizontal",
                    description: Text("OpenAI, Gemini, Claude veya OpenAI uyumlu bir servis bağlantısı ekleyin.")
                )
            } else {
                Section("Bağlantılar") {
                    ForEach(repository.connections) { connection in
                        ProviderConnectionRow(
                            connection: connection,
                            endpointMetadata: endpointMetadata,
                            onToggle: { isEnabled in
                                try repository.setEnabled(isEnabled, for: connection.id)
                            }
                        )
                    }
                    .onDelete(perform: deleteConnections)
                }
            }

            Section {
                Text("API anahtarları cihazın Keychain alanında tutulur. Model listesi yalnızca siz yenilediğinizde ilgili sağlayıcıya HTTPS üzerinden istek gönderilerek alınır.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .frame(maxWidth: 840)
        .frame(maxWidth: .infinity)
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Sağlayıcılar")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                EditButton()
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityIdentifier("providers.editConnections")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    isPresentingAddConnection = true
                } label: {
                    Label("Bağlantı ekle", systemImage: "plus")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityIdentifier("providers.addConnection")
            }
        }
        .sheet(isPresented: $isPresentingAddConnection) {
            NavigationStack {
                AddProviderConnectionView(repository: repository)
            }
        }
        .confirmationDialog(
            "Sağlayıcı bağlantıları silinsin mi?",
            isPresented: $isConfirmingConnectionDeletion,
            titleVisibility: .visible
        ) {
            Button("Bağlantıları ve API anahtarlarını kalıcı olarak sil", role: .destructive) {
                deletePendingConnections()
            }
            .accessibilityIdentifier("providers.confirmDeleteConnections")
            Button("İptal", role: .cancel) {
                pendingDeletionIDs = []
                pendingDeletionNames = []
            }
        } message: {
            Text("Seçilen \(pendingDeletionIDs.count) bağlantı ve ilgili API anahtarları Keychain'den kalıcı olarak silinecek: \(pendingDeletionNames.joined(separator: ", "))")
        }
        .alert("İşlem tamamlanamadı", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("Tamam", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "Bilinmeyen hata.")
        }
    }

    private func deleteConnections(at offsets: IndexSet) {
        let selected = offsets.map { repository.connections[$0] }
        guard !selected.isEmpty else { return }
        pendingDeletionIDs = selected.map(\.id)
        pendingDeletionNames = selected.map(\.name)
        isConfirmingConnectionDeletion = true
    }

    private func deletePendingConnections() {
        let ids = pendingDeletionIDs
        pendingDeletionIDs = []
        pendingDeletionNames = []

        for id in ids {
            do {
                try repository.removeConnection(id: id)
            } catch {
                DiagnosticLogStore.shared.record(.providerOperationFailed)
                errorMessage = UserFacingErrorMessage.message(
                    for: error,
                    fallback: "İşlem tamamlanamadı. Ayrıntılar gizlilik nedeniyle gösterilmedi."
                )
                return
            }
        }
    }
}

private struct ProviderConnectionRow: View {
    let connection: ProviderConnection
    let endpointMetadata: ModelEndpointMetadataRepository
    let onToggle: (Bool) throws -> Void

    @State private var models: [ModelEndpoint] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var isShowingError = false

    private let catalog = ProviderModelCatalog()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text(connection.name)
                        .font(.headline)
                    Text(connection.provider.displayName.uppercased())
                        .font(.caption2.weight(.semibold))
                        .tracking(0.5)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle(
                    "Etkin",
                    isOn: Binding(
                        get: { connection.isEnabled },
                        set: { newValue in
                            do {
                                try onToggle(newValue)
                            } catch {
                                DiagnosticLogStore.shared.record(.providerOperationFailed)
                                errorMessage = UserFacingErrorMessage.message(for: error, fallback: "İşlem tamamlanamadı. Ayrıntılar gizlilik nedeniyle gösterilmedi.")
                                isShowingError = true
                            }
                        }
                    )
                )
                .labelsHidden()
                .accessibilityLabel("Bağlantıyı etkinleştir: \(connection.name)")
                .accessibilityIdentifier("providers.connectionEnabled.\(connection.id.uuidString)")
            }

            if connection.baseURL != nil || connection.provider.defaultBaseURL != nil {
                Text(connection.endpointOrigin)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .accessibilityLabel("Sağlayıcı adresi: \(connection.endpointOrigin)")
            }

            Label("Keychain ile korunuyor", systemImage: "lock.shield.fill")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Color(uiColor: .tertiarySystemGroupedBackground), in: Capsule())

            Button {
                Task { await refreshModels() }
            } label: {
                HStack {
                    if isLoading {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                    Text(isLoading ? "Modeller alınıyor…" : "Modelleri yenile")
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .disabled(isLoading || !connection.isReadyForRequests)
            .frame(minHeight: 44, alignment: .leading)
            .accessibilityLabel("Modelleri yenile: \(connection.name)")
            .accessibilityIdentifier("providers.refreshModels.\(connection.id.uuidString)")

            if !models.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Erişilebilir modeller (\(models.count))")
                        .font(.subheadline.weight(.semibold))
                    ForEach(models) { model in
                        DisclosureGroup(model.displayName) {
                            Toggle("Akış desteği", isOn: boolBinding(for: model, keyPath: \.supportsStreaming))
                                .accessibilityIdentifier("providers.modelStreaming.\(model.modelID)")
                            Toggle("Araç çağırma desteği", isOn: boolBinding(for: model, keyPath: \.supportsTools))
                                .accessibilityIdentifier("providers.modelTools.\(model.modelID)")
                            Picker("Görseller", selection: modalityBinding(for: model, keyPath: \.images)) {
                                ForEach(ModalitySupport.allCases, id: \.self) { Text($0.localizedTitle).tag($0) }
                            }
                            Text("Bu Chat Completions adaptörü video ve belge aktarımını desteklemiyor.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text("API protokolü: \(model.apiProtocol.rawValue)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 12)
        .alert("Model listesi alınamadı", isPresented: $isShowingError) {
            Button("Tamam", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "Bilinmeyen hata.")
        }
    }

    private func currentModel(_ model: ModelEndpoint) -> ModelEndpoint {
        models.first(where: { $0.id == model.id }) ?? model
    }

    private func boolBinding(
        for model: ModelEndpoint,
        keyPath: WritableKeyPath<ModelEndpoint, Bool>
    ) -> Binding<Bool> {
        Binding(
            get: { currentModel(model)[keyPath: keyPath] },
            set: { value in
                updateModel(model) { $0[keyPath: keyPath] = value }
            }
        )
    }

    private func modalityBinding(
        for model: ModelEndpoint,
        keyPath: WritableKeyPath<ModelModalityCapabilities, ModalitySupport>
    ) -> Binding<ModalitySupport> {
        Binding(
            get: { currentModel(model).modalityCapabilities[keyPath: keyPath] },
            set: { value in
                updateModel(model) { $0.modalityCapabilities[keyPath: keyPath] = value }
            }
        )
    }

    private func updateModel(
        _ model: ModelEndpoint,
        mutation: (inout ModelEndpoint) -> Void
    ) {
        guard let index = models.firstIndex(where: { $0.id == model.id }) else { return }
        var updated = models[index]
        mutation(&updated)
        do {
            try endpointMetadata.update(updated)
            models[index] = updated
        } catch {
                DiagnosticLogStore.shared.record(.providerOperationFailed)
            errorMessage = UserFacingErrorMessage.message(for: error, fallback: "İşlem tamamlanamadı. Ayrıntılar gizlilik nedeniyle gösterilmedi.")
            isShowingError = true
        }
    }

    @MainActor
    private func refreshModels() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let discovered = try await catalog.fetchModels(for: connection)
            models = try endpointMetadata.mergeDiscovered(discovered)
        } catch {
                DiagnosticLogStore.shared.record(.providerOperationFailed)
            errorMessage = UserFacingErrorMessage.message(for: error, fallback: "İşlem tamamlanamadı. Ayrıntılar gizlilik nedeniyle gösterilmedi.")
            isShowingError = true
        }
    }
}

private struct AddProviderConnectionView: View {
    @ObservedObject var repository: ProviderConnectionRepository
    @Environment(\.dismiss) private var dismiss

    @State private var provider: AIProvider = .openAI
    @State private var name = ""
    @State private var baseURL = AIProvider.openAI.defaultBaseURL ?? ""
    @State private var apiKey = ""
    @State private var errorMessage: String?
    @FocusState private var focusedField: InputField?

    private enum InputField: Hashable {
        case name
        case baseURL
        case apiKey
    }

    private let supportedProviders: [AIProvider] = [
        .openAI, .gemini, .claude, .openAICompatible
    ]

    var body: some View {
        Form {
            Section("Servis") {
                Picker("Sağlayıcı", selection: $provider) {
                    ForEach(supportedProviders, id: \.self) { item in
                        Text(item.displayName).tag(item)
                    }
                }
                .onChange(of: provider) { _, newValue in
                    baseURL = newValue.defaultBaseURL ?? ""
                    if name.isEmpty {
                        name = newValue.displayName
                    }
                }
                .accessibilityIdentifier("providers.providerPicker")

                TextField("Bağlantı adı", text: $name)
                    .focused($focusedField, equals: .name)
                    .submitLabel(.next)
                    .onSubmit { focusedField = provider == .openAICompatible ? .baseURL : .apiKey }
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .accessibilityLabel("Bağlantı adı")
                    .accessibilityIdentifier("providers.connectionName")

                TextField("Base URL", text: $baseURL)
                    .focused($focusedField, equals: .baseURL)
                    .submitLabel(.next)
                    .onSubmit { focusedField = .apiKey }
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .disabled(provider != .openAICompatible)
                    .accessibilityLabel("Sağlayıcı Base URL")
                    .accessibilityHint("Yalnızca OpenAI uyumlu sağlayıcılar için düzenlenebilir.")
                    .accessibilityIdentifier("providers.baseURL")
            }

            Section("Kimlik doğrulama") {
                SecureField("API anahtarı", text: $apiKey)
                    .focused($focusedField, equals: .apiKey)
                    .submitLabel(.done)
                    .onSubmit(save)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityLabel("API anahtarı")
                    .accessibilityHint("Anahtar güvenli biçimde cihaz Keychain alanına kaydedilir.")
                    .accessibilityIdentifier("providers.apiKey")
            }

            Section {
                Label("Anahtar cihazda Keychain ile korunur; uygulama ayarlarına veya bağlantı kaydına düz metin olarak yazılmaz.", systemImage: "lock.shield")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .scrollContentBackground(.hidden)
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Yeni bağlantı")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Vazgeç") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Kaydet", action: save)
                    .accessibilityIdentifier("providers.saveConnection")
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                              || apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Bitti") {
                    focusedField = nil
                }
                .accessibilityIdentifier("providers.dismissKeyboard")
            }
        }
        .alert("Bağlantı eklenemedi", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("Tamam", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "Bilinmeyen hata.")
        }
    }

    private func save() {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        do {
            try repository.addConnection(
                name: name,
                provider: provider,
                baseURL: baseURL,
                apiKey: apiKey
            )
            dismiss()
        } catch {
                DiagnosticLogStore.shared.record(.providerOperationFailed)
            errorMessage = UserFacingErrorMessage.message(for: error, fallback: "İşlem tamamlanamadı. Ayrıntılar gizlilik nedeniyle gösterilmedi.")
        }
    }
}

private extension ModalitySupport {
    var localizedTitle: String {
        switch self {
        case .unknown: return "Bilinmiyor (kapalı)"
        case .unsupported: return "Desteklenmiyor"
        case .supported: return "Destekleniyor"
        }
    }
}
