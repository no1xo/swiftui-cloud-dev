import SwiftUI

struct DiagnosticsView: View {
    @StateObject private var store = DiagnosticLogStore.shared

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 48, height: 48)
                        .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Tanılama")
                            .font(.headline)
                        Text("\(store.entries.count) geçici olay")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 6)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("diagnostics.summary")
            }
            Section {
                Label("Yalnızca oturum belleğinde tutulur", systemImage: "lock.shield")
                    .font(.subheadline)
                Text("Tanılama kayıtları uygulama oturumu boyunca bellekte tutulur; uygulama kapatıldığında silinir. Sohbet metinleri, API anahtarları, istek gövdeleri ve tam hata açıklamaları kaydedilmez. Kayıtlar en fazla 200 olay ve 256 KB ile sınırlandırılır.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Son olaylar") {
                if store.entries.isEmpty {
                    ContentUnavailableView(
                        "Henüz kayıt yok",
                        systemImage: "doc.text.magnifyingglass",
                        description: Text("Uygulama olayları ve desteklenen hata kodları burada görünür.")
                    )
                } else {
                    ForEach(store.entries) { entry in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(entry.event.displayName).font(.body.weight(.medium))
                                Spacer()
                                Text(entry.event.level)
                                    .font(.caption.monospaced())
                                    .foregroundColor(entry.event.level == "ERROR" ? .red : .secondary)
                            }
                            Text(entry.timestamp.formatted(date: .abbreviated, time: .standard))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }

            Section {
                ShareLink(item: store.exportText) {
                    Label("Tanılama kayıtlarını paylaş", systemImage: "square.and.arrow.up")
                        .frame(minHeight: 44)
                }
                .disabled(store.entries.isEmpty)
                .accessibilityIdentifier("diagnostics.export")

                Button(role: .destructive) {
                    store.clear()
                } label: {
                    Label("Tüm kayıtları sil", systemImage: "trash").frame(minHeight: 44)
                }
                .disabled(store.entries.isEmpty)
                .accessibilityIdentifier("diagnostics.clear")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .frame(maxWidth: 840)
        .frame(maxWidth: .infinity)
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Hata kayıtları")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("diagnostics.logList")
    }
}
