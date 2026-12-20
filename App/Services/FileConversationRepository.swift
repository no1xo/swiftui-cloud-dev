import Foundation

/// File-backed conversation storage using atomic archive replacement.
///
/// The archive is deliberately app-owned and versioned. A future schema change
/// must add an explicit migration before changing the current schema version.
actor FileConversationRepository: ConversationRepository {
    private static let currentSchemaVersion = 1

    private struct Archive: Codable {
        let schemaVersion: Int
        let conversations: [Conversation]
    }

    enum PersistenceError: Error, Equatable {
        case invalidConversation(String)
        case corruptedArchive
        case unsupportedSchemaVersion(Int)
        case readFailed
        case writeFailed
    }

    private let fileURL: URL
    private var loadedRecords: [UUID: Conversation]?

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
        try persist(candidate)
        loadedRecords = candidate
    }

    private func loadIfNeeded() throws {
        guard loadedRecords == nil else { return }

        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            loadedRecords = [:]
            return
        }

        do {
            let data = try Data(contentsOf: fileURL)
            let archive = try JSONDecoder().decode(Archive.self, from: data)
            guard archive.schemaVersion == Self.currentSchemaVersion else {
                throw PersistenceError.unsupportedSchemaVersion(archive.schemaVersion)
            }

            var records: [UUID: Conversation] = [:]
            for conversation in archive.conversations {
                guard conversation.validationError == nil,
                      records[conversation.id] == nil else {
                    throw PersistenceError.corruptedArchive
                }
                records[conversation.id] = conversation
            }
            loadedRecords = records
        } catch let error as PersistenceError {
            throw error
        } catch {
            throw PersistenceError.corruptedArchive
        }
    }

    private func persist(_ records: [UUID: Conversation]) throws {
        let orderedConversations = records.values.sorted {
            $0.id.uuidString < $1.id.uuidString
        }
        let archive = Archive(
            schemaVersion: Self.currentSchemaVersion,
            conversations: orderedConversations
        )

        do {
            let directory = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(archive)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            throw PersistenceError.writeFailed
        }
    }
}
