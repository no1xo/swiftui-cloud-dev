import Foundation
import Combine

enum DiagnosticEvent: String, Codable, Equatable {
    case appLaunched
    case providerOperationFailed
    case modelRefreshFailed
    case chatRequestFailed

    var level: String { self == .appLaunched ? "INFO" : "ERROR" }

    var displayName: String {
        switch self {
        case .appLaunched: return "Uygulama başlatıldı"
        case .providerOperationFailed: return "Sağlayıcı işlemi başarısız"
        case .modelRefreshFailed: return "Model listesi yenilenemedi"
        case .chatRequestFailed: return "Sohbet isteği başarısız"
        }
    }
}

struct DiagnosticLogEntry: Identifiable, Codable {
    let id: UUID
    let timestamp: Date
    let event: DiagnosticEvent

    init(id: UUID = UUID(), timestamp: Date = Date(), event: DiagnosticEvent) {
        self.id = id
        self.timestamp = timestamp
        self.event = event
    }
}

/// Local-only temporary diagnostics. Never accepts free-form error or user data.
@MainActor
final class DiagnosticLogStore: ObservableObject {
    static let shared = DiagnosticLogStore()
    @Published private(set) var entries: [DiagnosticLogEntry] = []

    private let fileURL: URL
    private let maximumBytes = 256 * 1024
    private let maximumDisplayedEntries = 200

    init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let directory = FileManager.default.urls(
                for: .applicationSupportDirectory, in: .userDomainMask
            ).first ?? FileManager.default.temporaryDirectory
            self.fileURL = directory
                .appendingPathComponent("SwiftUICloudDev", isDirectory: true)
                .appendingPathComponent("diagnostics.jsonl")
        }
        loadEntries()
    }

    var exportURL: URL { fileURL }

    func record(_ event: DiagnosticEvent) {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            var data = (try? Data(contentsOf: fileURL)) ?? Data()
            data.append(try encoder.encode(DiagnosticLogEntry(event: event)))
            data.append(0x0A)

            var lines = String(decoding: data, as: UTF8.self).split(separator: "\n")
            while lines.count > maximumDisplayedEntries * 2 ||
                Data(lines.joined(separator: "\n").utf8).count > maximumBytes {
                guard !lines.isEmpty else { break }
                lines.removeFirst()
            }
            try Data(lines.joined(separator: "\n").utf8).write(to: fileURL, options: .atomic)
            loadEntries()
        } catch {
            // Diagnostics must never interrupt normal application behavior.
        }
    }

    func clear() {
        try? FileManager.default.removeItem(at: fileURL)
        entries = []
    }

    private func loadEntries() {
        guard let data = try? Data(contentsOf: fileURL) else {
            entries = []
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        entries = Array(
            String(decoding: data, as: UTF8.self)
                .split(separator: "\n")
                .suffix(maximumDisplayedEntries)
                .compactMap { try? decoder.decode(DiagnosticLogEntry.self, from: Data($0.utf8)) }
                .reversed()
        )
    }
}
