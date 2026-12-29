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

struct DiagnosticLogEntry: Identifiable, Codable, Equatable {
    let id: UUID
    let timestamp: Date
    let event: DiagnosticEvent

    init(id: UUID = UUID(), timestamp: Date = Date(), event: DiagnosticEvent) {
        self.id = id
        self.timestamp = timestamp
        self.event = event
    }
}

/// Session-scoped diagnostics. Never accepts free-form error or user data.
@MainActor
final class DiagnosticLogStore: ObservableObject {
    static let shared = DiagnosticLogStore()

    @Published private(set) var entries: [DiagnosticLogEntry] = []

    private let maximumBytes = 256 * 1024
    private let maximumDisplayedEntries = 200

    func record(_ event: DiagnosticEvent) {
        entries.insert(DiagnosticLogEntry(event: event), at: 0)

        while entries.count > maximumDisplayedEntries || exportData.count > maximumBytes {
            guard !entries.isEmpty else { break }
            entries.removeLast()
        }
    }

    func clear() {
        entries.removeAll(keepingCapacity: false)
    }

    /// JSONL text is generated on demand and is never written to persistent storage.
    var exportText: String {
        String(decoding: exportData, as: UTF8.self)
    }

    private var exportData: Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return entries.reversed().compactMap { try? encoder.encode($0) }
            .reduce(into: Data()) { result, line in
                result.append(line)
                result.append(0x0A)
            }
    }
}
