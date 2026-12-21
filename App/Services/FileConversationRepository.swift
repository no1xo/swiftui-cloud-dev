import Foundation

/// File-backed conversation storage using atomic archive replacement.
///
/// The archive is deliberately app-owned and versioned. A future schema change
/// must add an explicit migration before changing the current schema version.
actor FileConversationRepository: ConversationRepository {
    enum PersistenceError: Error, Equatable {
        case invalidConversation(String)
        case corruptedArchive
        case unsupportedSchemaVersion(Int)
        case readFailed
        case writeFailed
        case importWouldOverwriteExistingData
        case archiveTooLarge
        case backupUnavailable
    }

    private let fileURL: URL
    private var loadedRecords: [UUID: Conversation]?

    private var backupURL: URL {
        fileURL.appendingPathExtension("backup")
    }

    /// Explicitly restores the last known-good archive. Recovery is never automatic.
    func restoreLastKnownGoodBackup() async throws {
        guard FileManager.default.fileExists(atPath: backupURL.path) else {
            throw PersistenceError.backupUnavailable
        }

        let backupData: Data
        let restoredRecords: [UUID: Conversation]
        do {
            backupData = try Data(contentsOf: backupURL)
            restoredRecords = try Self.decodeArchive(backupData)
        } catch let error as PersistenceError {
            throw error
        } catch {
            throw PersistenceError.readFailed
        }

        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try backupData.write(to: fileURL, options: .atomic)
            loadedRecords = restoredRecords
        } catch {
            throw PersistenceError.writeFailed
        }
    }

    /// Returns a validated, deterministic archive suitable for user-initiated export.
    func exportArchive() async throws -> Data {
        try loadIfNeeded()
        return try Self.encodedArchive(from: loadedRecords ?? [:])
    }

    /// Imports a complete archive. Existing records are preserved unless replacement
    /// is explicitly requested; validation completes before persistent state changes.
    func importArchive(_ data: Data, replacingExisting: Bool = false) async throws {
        let importedRecords = try Self.decodeArchive(data)

        try loadIfNeeded()
        let currentRecords = loadedRecords ?? [:]
        guard replacingExisting || currentRecords.isEmpty else {
            throw PersistenceError.importWouldOverwriteExistingData
        }

        try persist(importedRecords)
        loadedRecords = importedRecords
    }

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    func conversation(id: UUID) async throws -> Conversation? {
        try loadIfNeeded()
        return loadedRecords?[id]
    }

    func summaries() async throws -> [ConversationSummary] {
        try loadIfNeeded()
        let conversations = loadedRecords.map { Array($0.values) } ?? []
        return conversations
            .map(ConversationSummary.init)
            .sorted {
                if $0.updatedAt == $1.updatedAt {
                    return $0.id.uuidString < $1.id.uuidString
                }
                return $0.updatedAt > $1.updatedAt
            }
    }

    func save(_ conversation: Conversation) async throws {
        if let validationError = conversation.validationError {
            throw PersistenceError.invalidConversation(validationError)
        }
        try loadIfNeeded()

        var candidate = loadedRecords ?? [:]
        candidate[conversation.id] = conversation
        try persist(candidate)
        loadedRecords = candidate
    }

    func deleteConversation(id: UUID) async throws {
        try loadIfNeeded()
        guard var candidate = loadedRecords, candidate.removeValue(forKey: id) != nil else {
            return
        }
        try persistAfterDeletion(candidate)
        loadedRecords = candidate
    }

    private func persistAfterDeletion(_ records: [UUID: Conversation]) throws {
        do {
            let data = try Self.encodedArchive(from: records)
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )

            // A recovery backup must not restore records explicitly deleted by the user.
            if FileManager.default.fileExists(atPath: backupURL.path) {
                try FileManager.default.removeItem(at: backupURL)
            }
            try data.write(to: fileURL, options: .atomic)
        } catch let error as PersistenceError {
            throw error
        } catch {
            throw PersistenceError.writeFailed
        }
    }

    private func loadIfNeeded() throws {
        guard loadedRecords == nil else { return }

        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            loadedRecords = [:]
            return
        }

        do {
            let data = try Data(contentsOf: fileURL)
            loadedRecords = try Self.decodeArchive(data)
        } catch let error as PersistenceError {
            throw error
        } catch {
            throw PersistenceError.corruptedArchive
        }
    }

    private func persist(_ records: [UUID: Conversation]) throws {
        do {
            let data = try Self.encodedArchive(from: records)
            let directory = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )

            // Rotate only a fully validated primary archive. The backup write is
            // atomic and must finish before the primary archive is replaced.
            if FileManager.default.fileExists(atPath: fileURL.path) {
                let currentData = try Data(contentsOf: fileURL)
                _ = try Self.decodeArchive(currentData)
                try currentData.write(to: backupURL, options: .atomic)
            }

            try data.write(to: fileURL, options: .atomic)
        } catch let error as PersistenceError {
            throw error
        } catch {
            throw PersistenceError.writeFailed
        }
    }

    private static func encodedArchive(from records: [UUID: Conversation]) throws -> Data {
        do {
            return try ConversationArchiveCodec.encode(Array(records.values))
        } catch let error as ConversationArchiveCodecError {
            throw mapArchiveError(error)
        }
    }

    private static func decodeArchive(_ data: Data) throws -> [UUID: Conversation] {
        do {
            let conversations = try ConversationArchiveCodec.decode(data)
            return Dictionary(uniqueKeysWithValues: conversations.map { ($0.id, $0) })
        } catch let error as ConversationArchiveCodecError {
            throw mapArchiveError(error)
        }
    }

    private static func mapArchiveError(
        _ error: ConversationArchiveCodecError
    ) -> PersistenceError {
        switch error {
        case .invalidConversation(let reason):
            .invalidConversation(reason)
        case .corruptedArchive:
            .corruptedArchive
        case .unsupportedSchemaVersion(let version):
            .unsupportedSchemaVersion(version)
        case .archiveTooLarge:
            .archiveTooLarge
        }
    }
}
