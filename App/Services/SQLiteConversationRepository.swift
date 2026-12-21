import Foundation
import SQLite3

enum SQLiteConversationRepositoryError: Error, Equatable {
    case invalidConversation(String)
    case corruptedStore
    case unsupportedSchemaVersion(Int)
    case storeUnavailable
    case invalidStoredConversation
    case sqliteFailure(Int32)
    case importWouldOverwriteExistingData
    case archiveTooLarge
    case backupUnavailable
    case recoveryFailed
    case legacyMigrationConflict
    case legacyMigrationVerificationFailed
    case legacyCleanupFailed
}

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

private final class SQLiteStatement {
    private let database: OpaquePointer
    private let handle: OpaquePointer

    init(database: OpaquePointer, sql: String) throws {
        var statement: OpaquePointer?
        let result = sql.withCString { sqlite3_prepare_v2(database, $0, -1, &statement, nil) }
        guard result == SQLITE_OK, let statement else {
            throw Self.failure(database: database, code: result)
        }
        self.database = database
        self.handle = statement
    }

    deinit {
        sqlite3_finalize(handle)
    }

    func bind(_ value: String, at index: Int32) throws {
        let byteCount = Int32(value.utf8.count)
        let result = value.withCString {
            sqlite3_bind_text(handle, index, $0, byteCount, sqliteTransient)
        }
        try check(result)
    }

    func bind(_ value: Int, at index: Int32) throws {
        try check(sqlite3_bind_int64(handle, index, sqlite3_int64(value)))
    }

    func bind(_ value: Double, at index: Int32) throws {
        try check(sqlite3_bind_double(handle, index, value))
    }

    func bind(_ value: Data, at index: Int32) throws {
        let result = value.withUnsafeBytes { bytes in
            sqlite3_bind_blob(
                handle,
                index,
                bytes.baseAddress,
                Int32(bytes.count),
                sqliteTransient
            )
        }
        try check(result)
    }

    func step() throws -> Int32 {
        let result = sqlite3_step(handle)
        guard result == SQLITE_ROW || result == SQLITE_DONE else {
            throw Self.failure(database: database, code: result)
        }
        return result
    }

    func string(at index: Int32) -> String? {
        guard let value = sqlite3_column_text(handle, index) else { return nil }
        let count = Int(sqlite3_column_bytes(handle, index))
        let buffer = UnsafeBufferPointer(start: value, count: count)
        return String(bytes: buffer, encoding: .utf8)
    }

    func integer(at index: Int32) -> Int {
        Int(sqlite3_column_int64(handle, index))
    }

    func double(at index: Int32) -> Double {
        sqlite3_column_double(handle, index)
    }

    func data(at index: Int32) -> Data {
        let count = Int(sqlite3_column_bytes(handle, index))
        guard count > 0, let bytes = sqlite3_column_blob(handle, index) else {
            return Data()
        }
        return Data(bytes: bytes, count: count)
    }

    private func check(_ result: Int32) throws {
        guard result == SQLITE_OK else {
            throw Self.failure(database: database, code: result)
        }
    }

    private static func failure(database: OpaquePointer, code: Int32) -> SQLiteConversationRepositoryError {
        .sqliteFailure(code)
    }
}

private final class SQLiteConnection {
    private static let configurationLock = NSLock()
    private(set) var handle: OpaquePointer?

    init(url: URL, configure: Bool = true) throws {
        var database: OpaquePointer?
        let result = url.path.withCString {
            sqlite3_open_v2(
                $0,
                &database,
                SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX,
                nil
            )
        }
        if result != SQLITE_OK {
                if let openedDatabase = database { sqlite3_close_v2(openedDatabase) }
            throw SQLiteConversationRepositoryError.sqliteFailure(result)
        }
        guard let database else {
            throw SQLiteConversationRepositoryError.sqliteFailure(SQLITE_ERROR)
        }
        handle = database
        sqlite3_busy_timeout(database, 5_000)

        if configure {
            do {
                try Self.configurationLock.withLock {
                    try execute("PRAGMA foreign_keys = ON")
                    let journalMode = try scalarString("PRAGMA journal_mode")
                    if journalMode?.lowercased() != "wal" {
                        try execute("PRAGMA journal_mode = WAL")
                    }
                    try execute("PRAGMA synchronous = FULL")
                }
            } catch {
                try? close()
                throw error
            }
        }
    }

    deinit {
        if let handle {
            sqlite3_close_v2(handle)
        }
    }

    func execute(_ sql: String) throws {
        guard let handle else { throw SQLiteConversationRepositoryError.storeUnavailable }
        var errorMessage: UnsafeMutablePointer<CChar>?
        let result = sql.withCString { sqlite3_exec(handle, $0, nil, nil, &errorMessage) }
        guard result == SQLITE_OK else {
            if let errorMessage { sqlite3_free(errorMessage) }
            throw SQLiteConversationRepositoryError.sqliteFailure(result)
        }
        if let errorMessage { sqlite3_free(errorMessage) }
    }

    func prepare(_ sql: String) throws -> SQLiteStatement {
        guard let handle else { throw SQLiteConversationRepositoryError.storeUnavailable }
        return try SQLiteStatement(database: handle, sql: sql)
    }

    func scalarInt(_ sql: String) throws -> Int {
        let statement = try prepare(sql)
        guard try statement.step() == SQLITE_ROW else {
            throw SQLiteConversationRepositoryError.invalidStoredConversation
        }
        return statement.integer(at: 0)
    }

    func scalarString(_ sql: String) throws -> String? {
        let statement = try prepare(sql)
        guard try statement.step() == SQLITE_ROW else { return nil }
        return statement.string(at: 0)
    }

    func integrityCheck() throws -> Bool {
        let statement = try prepare("PRAGMA integrity_check")
        guard try statement.step() == SQLITE_ROW else { return false }
        return statement.string(at: 0) == "ok"
    }

    func foreignKeyCheck() throws -> Bool {
        let statement = try prepare("PRAGMA foreign_key_check")
        return try statement.step() == SQLITE_DONE
    }

    func withTransaction<T>(_ operation: () throws -> T) throws -> T {
        try execute("BEGIN IMMEDIATE")
        do {
            let result = try operation()
            try execute("COMMIT")
            return result
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    func backup(to destinationURL: URL) throws {
        if FileManager.default.fileExists(atPath: destinationURL.path) {
            try FileManager.default.removeItem(at: destinationURL)
        }
        let destination = try SQLiteConnection(url: destinationURL, configure: false)
        guard let sourceHandle = handle, let destinationHandle = destination.handle else {
            throw SQLiteConversationRepositoryError.storeUnavailable
        }
        guard let backup = sqlite3_backup_init(destinationHandle, "main", sourceHandle, "main") else {
            throw SQLiteConversationRepositoryError.sqliteFailure(sqlite3_errcode(destinationHandle))
        }
        var stepResult = sqlite3_backup_step(backup, -1)
        var attempts = 0
        while (stepResult == SQLITE_BUSY || stepResult == SQLITE_LOCKED) && attempts < 50 {
            sqlite3_sleep(10)
            stepResult = sqlite3_backup_step(backup, -1)
            attempts += 1
        }
        let finishResult = sqlite3_backup_finish(backup)
        guard stepResult == SQLITE_DONE, finishResult == SQLITE_OK else {
            throw SQLiteConversationRepositoryError.sqliteFailure(
                finishResult == SQLITE_OK ? stepResult : finishResult
            )
        }
        try destination.close()
    }

    func restore(from source: SQLiteConnection) throws {
        guard let destinationHandle = handle, let sourceHandle = source.handle else {
            throw SQLiteConversationRepositoryError.storeUnavailable
        }
        guard let backup = sqlite3_backup_init(destinationHandle, "main", sourceHandle, "main") else {
            throw SQLiteConversationRepositoryError.sqliteFailure(sqlite3_errcode(destinationHandle))
        }
        var result = sqlite3_backup_step(backup, -1)
        var attempts = 0
        while (result == SQLITE_BUSY || result == SQLITE_LOCKED) && attempts < 50 {
            sqlite3_sleep(10)
            result = sqlite3_backup_step(backup, -1)
            attempts += 1
        }
        let finishResult = sqlite3_backup_finish(backup)
        guard result == SQLITE_DONE, finishResult == SQLITE_OK else {
            throw SQLiteConversationRepositoryError.sqliteFailure(
                finishResult == SQLITE_OK ? result : finishResult
            )
        }
    }

    func close() throws {
        guard let handle else { return }
        let result = sqlite3_close_v2(handle)
        guard result == SQLITE_OK else {
            throw SQLiteConversationRepositoryError.sqliteFailure(result)
        }
        self.handle = nil
    }
}

actor SQLiteConversationRepository: ConversationRepository {
    private let storeURL: URL
    private let backupURL: URL
    private let legacyArchiveURL: URL?
    private var connection: SQLiteConnection?
    private var initialized = false
    private var legacyCleanupPending = false

    init(databaseURL: URL, legacyArchiveURL: URL? = nil) {
        self.storeURL = databaseURL
        self.backupURL = databaseURL.appendingPathExtension("backup")
        self.legacyArchiveURL = legacyArchiveURL
    }

    func conversation(id: UUID) async throws -> Conversation? {
        let connection = try requireConnection()
        let statement = try connection.prepare(
            "SELECT id, title, created_at, updated_at, message_count FROM conversations WHERE id = ?"
        )
        try statement.bind(id.uuidString, at: 1)
        guard try statement.step() == SQLITE_ROW,
              let storedID = statement.string(at: 0),
              let title = statement.string(at: 1),
              let parsedID = UUID(uuidString: storedID) else {
            return nil
        }
        let createdAt = Date(timeIntervalSince1970: statement.double(at: 2))
        let updatedAt = Date(timeIntervalSince1970: statement.double(at: 3))
        let expectedMessageCount = statement.integer(at: 4)
        let messages = try fetchMessages(conversationID: parsedID, using: connection)
        let conversation = Conversation(
            id: parsedID,
            title: title,
            createdAt: createdAt,
            updatedAt: updatedAt,
            messages: messages
        )
        guard conversation.validationError == nil,
              messages.count == expectedMessageCount else {
            throw SQLiteConversationRepositoryError.invalidStoredConversation
        }
        return conversation
    }

    func summaries() async throws -> [ConversationSummary] {
        let connection = try requireConnection()
        let statement = try connection.prepare(
            """
            SELECT id, title, updated_at, message_count
            FROM conversations
            ORDER BY updated_at DESC, id ASC
            """
        )
        var summaries: [ConversationSummary] = []
        while try statement.step() == SQLITE_ROW {
            guard let rawID = statement.string(at: 0),
                  let id = UUID(uuidString: rawID),
                  let title = statement.string(at: 1) else {
                throw SQLiteConversationRepositoryError.invalidStoredConversation
            }
            guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  title.utf8.count <= Conversation.maximumTitleBytes else {
                throw SQLiteConversationRepositoryError.invalidStoredConversation
            }
            let messageCount = statement.integer(at: 3)
            guard messageCount >= 0 else {
                throw SQLiteConversationRepositoryError.invalidStoredConversation
            }
            summaries.append(
                ConversationSummary(
                    id: id,
                    title: title,
                    updatedAt: Date(timeIntervalSince1970: statement.double(at: 2)),
                    messageCount: messageCount
                )
            )
        }
        return summaries
    }

    func save(_ conversation: Conversation) async throws {
        if let reason = conversation.validationError {
            throw SQLiteConversationRepositoryError.invalidConversation(reason)
        }
        let connection = try requireConnection()
        try connection.withTransaction {
            try insertConversationRow(conversation, into: connection)
            try deleteMessages(conversationID: conversation.id, using: connection)
            for (ordinal, message) in conversation.messages.enumerated() {
                try insertMessage(
                    message,
                    conversationID: conversation.id,
                    ordinal: ordinal,
                    into: connection
                )
            }
        }
    }

    func deleteConversation(id: UUID) async throws {
        let connection = try requireConnection()
        let exists: Bool
        do {
            let statement = try connection.prepare(
                "SELECT 1 FROM conversations WHERE id = ?"
            )
            try statement.bind(id.uuidString, at: 1)
            exists = try statement.step() == SQLITE_ROW
        }
        guard exists else { return }

        // A local recovery backup must not resurrect an explicitly deleted record.
        try invalidateRecoveryBackup()
        try connection.withTransaction {
            try deleteMessages(conversationID: id, using: connection)
            let statement = try connection.prepare("DELETE FROM conversations WHERE id = ?")
            try statement.bind(id.uuidString, at: 1)
            _ = try statement.step()
        }
    }

    func exportArchive() async throws -> Data {
        do {
            return try ConversationArchiveCodec.encode(allConversations())
        } catch let error as ConversationArchiveCodecError {
            throw Self.mapArchiveError(error)
        }
    }

    func importArchive(_ data: Data, replacingExisting: Bool = false) async throws {
        let imported: [Conversation]
        do {
            imported = try ConversationArchiveCodec.decode(data)
        } catch let error as ConversationArchiveCodecError {
            throw Self.mapArchiveError(error)
        }
        let connection = try requireConnection()
        let existingCount = try connection.scalarInt("SELECT COUNT(*) FROM conversations")
        guard replacingExisting || existingCount == 0 else {
            throw SQLiteConversationRepositoryError.importWouldOverwriteExistingData
        }
        if replacingExisting {
            try invalidateRecoveryBackup()
        }

        try connection.withTransaction {
            if replacingExisting {
                try connection.execute("DELETE FROM messages")
                try connection.execute("DELETE FROM conversations")
            }
            for conversation in imported {
                try insertConversationRow(conversation, into: connection)
                for (ordinal, message) in conversation.messages.enumerated() {
                    try insertMessage(
                        message,
                        conversationID: conversation.id,
                        ordinal: ordinal,
                        into: connection
                    )
                }
            }
            let persisted = try allConversations(using: connection)
            let expected = imported.sorted { $0.id.uuidString < $1.id.uuidString }
            guard persisted == expected else {
                throw SQLiteConversationRepositoryError.recoveryFailed
            }
        }
    }

    func createRecoverySnapshot() async throws -> Data {
        let connection = try requireConnection()
        try connection.backup(to: backupURL)
        return try Data(contentsOf: backupURL)
    }

    func restoreLastKnownGoodBackup() async throws {
        guard FileManager.default.fileExists(atPath: backupURL.path) else {
            throw SQLiteConversationRepositoryError.backupUnavailable
        }

        let source = try SQLiteConnection(url: backupURL, configure: false)
        guard try source.integrityCheck(),
              try source.foreignKeyCheck(),
              try validateStore(using: source) else {
            try? source.close()
            throw SQLiteConversationRepositoryError.recoveryFailed
        }

        if let current = connection {
            try current.close()
        }
        connection = nil
        initialized = false

        for suffix in ["", "-wal", "-shm"] {
            let path = URL(fileURLWithPath: storeURL.path + suffix)
            if FileManager.default.fileExists(atPath: path.path) {
                try FileManager.default.removeItem(at: path)
            }
        }

        let destination = try SQLiteConnection(url: storeURL)
        do {
            try destination.restore(from: source)
            try Self.migrate(destination)
            guard try destination.integrityCheck(),
                  try destination.foreignKeyCheck(),
                  try validateStore(using: destination) else {
                throw SQLiteConversationRepositoryError.recoveryFailed
            }
            try source.close()
            connection = destination
            initialized = true
        } catch {
            try? source.close()
            try? destination.close()
            throw SQLiteConversationRepositoryError.recoveryFailed
        }
    }

    func integrityCheck() async throws -> Bool {
        let connection = try requireConnection()
        guard try connection.integrityCheck(),
              try connection.foreignKeyCheck() else { return false }
        let conversations = try allConversations()
        return conversations.allSatisfy { $0.validationError == nil }
            && Set(conversations.map(\.id)).count == conversations.count
    }

    func schemaVersion() async throws -> Int {
        try requireConnection().scalarInt("PRAGMA user_version")
    }

    private func ensureInitialized() throws {
        if initialized {
            if legacyCleanupPending {
                try cleanupLegacyArchiveFiles()
                legacyCleanupPending = false
            }
            return
        }

        let fileManager = FileManager.default
        let databaseAlreadyExists = fileManager.fileExists(atPath: storeURL.path)
        var prevalidatedLegacyData: Data?
        if !databaseAlreadyExists,
           let legacyArchiveURL,
           fileManager.fileExists(atPath: legacyArchiveURL.path) {
            let data = try Data(contentsOf: legacyArchiveURL)
            do {
                _ = try ConversationArchiveCodec.decode(data)
            } catch let error as ConversationArchiveCodecError {
                throw Self.mapArchiveError(error)
            }
            prevalidatedLegacyData = data
        }

        let storeDirectory = storeURL.deletingLastPathComponent()
        try fileManager.createDirectory(
            at: storeDirectory,
            withIntermediateDirectories: true
        )
        #if os(iOS)
        do {
            try fileManager.setAttributes(
                [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                ofItemAtPath: storeDirectory.path
            )
        } catch {
            throw SQLiteConversationRepositoryError.storeUnavailable
        }
        #endif
        let newConnection = try SQLiteConnection(url: storeURL)
        do {
            try Self.migrate(newConnection)
            try newConnection.withTransaction {
                let migrationState = try metadataValue(
                    "legacy_archive_migration",
                    using: newConnection
                )
                guard migrationState != "complete" else { return }

                let legacyData: Data?
                if let prevalidatedLegacyData {
                    legacyData = prevalidatedLegacyData
                } else if let legacyArchiveURL,
                          fileManager.fileExists(atPath: legacyArchiveURL.path) {
                    legacyData = try Data(contentsOf: legacyArchiveURL)
                } else {
                    legacyData = nil
                }

                if let legacyData {
                    let imported: [Conversation]
                    do {
                        imported = try ConversationArchiveCodec.decode(legacyData)
                    } catch let error as ConversationArchiveCodecError {
                        throw Self.mapArchiveError(error)
                    }
                    let existing = try allConversations(using: newConnection)
                    let expected = imported.sorted {
                        $0.id.uuidString < $1.id.uuidString
                    }
                    if existing.isEmpty {
                        for conversation in expected {
                            try insertConversationRow(conversation, into: newConnection)
                            for (ordinal, message) in conversation.messages.enumerated() {
                                try insertMessage(
                                    message,
                                    conversationID: conversation.id,
                                    ordinal: ordinal,
                                    into: newConnection
                                )
                            }
                        }
                    } else if existing != expected {
                        throw SQLiteConversationRepositoryError.legacyMigrationConflict
                    }

                    let migrated = try allConversations(using: newConnection)
                    guard migrated == expected else {
                        throw SQLiteConversationRepositoryError.legacyMigrationVerificationFailed
                    }
                }

                try setMetadata(
                    "legacy_archive_migration",
                    value: "complete",
                    using: newConnection
                )
            }

            connection = newConnection
            initialized = true
            legacyCleanupPending = legacyArchiveURL != nil
            if legacyCleanupPending {
                try cleanupLegacyArchiveFiles()
                legacyCleanupPending = false
            }
        } catch {
            if !initialized {
                try? newConnection.close()
            }
            throw error
        }
    }

    private func metadataValue(
        _ key: String,
        using connection: SQLiteConnection
    ) throws -> String? {
        let statement = try connection.prepare(
            "SELECT value FROM repository_metadata WHERE key = ?"
        )
        try statement.bind(key, at: 1)
        guard try statement.step() == SQLITE_ROW else { return nil }
        return statement.string(at: 0)
    }

    private func setMetadata(
        _ key: String,
        value: String,
        using connection: SQLiteConnection
    ) throws {
        let statement = try connection.prepare(
            """
            INSERT INTO repository_metadata(key, value)
            VALUES(?, ?)
            ON CONFLICT(key) DO UPDATE SET value = excluded.value
            """
        )
        try statement.bind(key, at: 1)
        try statement.bind(value, at: 2)
        _ = try statement.step()
    }

    private func cleanupLegacyArchiveFiles() throws {
        guard let legacyArchiveURL else { return }
        let legacyBackupURL = legacyArchiveURL.appendingPathExtension("backup")
        for url in [legacyArchiveURL, legacyBackupURL] {
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            do {
                try FileManager.default.removeItem(at: url)
            } catch {
                // Another repository instance may have completed the same cleanup.
                guard !FileManager.default.fileExists(atPath: url.path) else {
                    throw SQLiteConversationRepositoryError.legacyCleanupFailed
                }
            }
        }
    }

    private func requireConnection() throws -> SQLiteConnection {
        try ensureInitialized()
        guard let connection else { throw SQLiteConversationRepositoryError.storeUnavailable }
        return connection
    }

    private func invalidateRecoveryBackup() throws {
        if FileManager.default.fileExists(atPath: backupURL.path) {
            do {
                try FileManager.default.removeItem(at: backupURL)
            } catch {
                throw SQLiteConversationRepositoryError.recoveryFailed
            }
        }
    }

    private static func mapArchiveError(
        _ error: ConversationArchiveCodecError
    ) -> SQLiteConversationRepositoryError {
        switch error {
        case .invalidConversation(let reason):
            .invalidConversation(reason)
        case .corruptedArchive:
            .corruptedStore
        case .unsupportedSchemaVersion(let version):
            .unsupportedSchemaVersion(version)
        case .archiveTooLarge:
            .archiveTooLarge
        }
    }

    private func validateStore(using connection: SQLiteConnection) throws -> Bool {
        let statement = try connection.prepare("SELECT id FROM conversations ORDER BY id ASC")
        var identifiers: [UUID] = []
        while try statement.step() == SQLITE_ROW {
            guard let rawID = statement.string(at: 0),
                  let id = UUID(uuidString: rawID) else { return false }
            identifiers.append(id)
        }
        for id in identifiers {
            guard let conversation = try fetchConversation(id: id, using: connection),
                  conversation.validationError == nil else {
                return false
            }
        }
        return true
    }

    private static func migrate(_ connection: SQLiteConnection) throws {
        try connection.withTransaction {
            var version = try connection.scalarInt("PRAGMA user_version")
            if version == 0 {
                try Self.createVersionOneSchema(in: connection)
                try connection.execute("PRAGMA user_version = 1")
                version = 1
            }
            if version == 1 {
                try connection.execute(
                    "ALTER TABLE messages ADD COLUMN ordinal INTEGER NOT NULL DEFAULT 0"
                )
                try connection.execute(
                    """
                    UPDATE messages
                    SET ordinal = (
                        SELECT COUNT(*) - 1
                        FROM messages AS earlier
                        WHERE earlier.conversation_id = messages.conversation_id
                          AND (
                              earlier.created_at < messages.created_at
                              OR (
                                  earlier.created_at = messages.created_at
                                  AND earlier.id <= messages.id
                              )
                          )
                    )
                    """
                )
                try connection.execute(
                    "CREATE INDEX idx_messages_conversation_ordinal ON messages(conversation_id, ordinal, id)"
                )
                try connection.execute(
                    "CREATE INDEX idx_conversations_updated_at ON conversations(updated_at DESC, id ASC)"
                )
                try connection.execute("PRAGMA user_version = 2")
                version = 2
            }
            if version == 2 {
                try connection.execute(
                    """
                    CREATE TABLE repository_metadata (
                        key TEXT PRIMARY KEY NOT NULL,
                        value TEXT NOT NULL
                    )
                    """
                )
                try connection.execute("PRAGMA user_version = 3")
                version = 3
            }
            if version == 3 {
                try connection.execute(
                    """
                    CREATE TABLE message_attachments (
                        id TEXT PRIMARY KEY NOT NULL,
                        message_id TEXT NOT NULL REFERENCES messages(id) ON DELETE CASCADE,
                        file_name TEXT NOT NULL,
                        mime_type TEXT NOT NULL,
                        kind TEXT NOT NULL,
                        data BLOB NOT NULL,
                        ordinal INTEGER NOT NULL,
                        UNIQUE(message_id, ordinal)
                    )
                    """
                )
                try connection.execute(
                    "CREATE INDEX idx_message_attachments_message_ordinal ON message_attachments(message_id, ordinal)"
                )
                try connection.execute("PRAGMA user_version = 4")
                version = 4
            }
            guard version == 4 else {
                throw SQLiteConversationRepositoryError.unsupportedSchemaVersion(version)
            }
        }
    }

    private static func createVersionOneSchema(
        in connection: SQLiteConnection
    ) throws {
        try connection.execute(
            """
            CREATE TABLE conversations (
                id TEXT PRIMARY KEY NOT NULL,
                title TEXT NOT NULL,
                created_at REAL NOT NULL,
                updated_at REAL NOT NULL,
                message_count INTEGER NOT NULL
            )
            """
        )
        try connection.execute(
            """
            CREATE TABLE messages (
                id TEXT PRIMARY KEY NOT NULL,
                conversation_id TEXT NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
                role TEXT NOT NULL,
                content TEXT NOT NULL,
                created_at REAL NOT NULL
            )
            """
        )
    }

    private func insertConversationRow(
        _ conversation: Conversation,
        into connection: SQLiteConnection
    ) throws {
        let statement = try connection.prepare(
            """
            INSERT INTO conversations(id, title, created_at, updated_at, message_count)
            VALUES(?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                title = excluded.title,
                created_at = excluded.created_at,
                updated_at = excluded.updated_at,
                message_count = excluded.message_count
            """
        )
        try statement.bind(conversation.id.uuidString, at: 1)
        try statement.bind(conversation.title, at: 2)
        try statement.bind(conversation.createdAt.timeIntervalSince1970, at: 3)
        try statement.bind(conversation.updatedAt.timeIntervalSince1970, at: 4)
        try statement.bind(conversation.messages.count, at: 5)
        _ = try statement.step()
    }

    private func insertMessage(
        _ message: ConversationMessage,
        conversationID: UUID,
        ordinal: Int,
        into connection: SQLiteConnection
    ) throws {
        let statement = try connection.prepare(
            """
            INSERT INTO messages(id, conversation_id, role, content, created_at, ordinal)
            VALUES(?, ?, ?, ?, ?, ?)
            """
        )
        try statement.bind(message.id.uuidString, at: 1)
        try statement.bind(conversationID.uuidString, at: 2)
        try statement.bind(message.role.rawValue, at: 3)
        try statement.bind(message.content, at: 4)
        try statement.bind(message.createdAt.timeIntervalSince1970, at: 5)
        try statement.bind(ordinal, at: 6)
        _ = try statement.step()

        for (attachmentOrdinal, attachment) in message.attachments.enumerated() {
            let attachmentStatement = try connection.prepare(
                """
                INSERT INTO message_attachments(id, message_id, file_name, mime_type, kind, data, ordinal)
                VALUES(?, ?, ?, ?, ?, ?, ?)
                """
            )
            try attachmentStatement.bind(attachment.id.uuidString, at: 1)
            try attachmentStatement.bind(message.id.uuidString, at: 2)
            try attachmentStatement.bind(attachment.fileName, at: 3)
            try attachmentStatement.bind(attachment.mimeType, at: 4)
            try attachmentStatement.bind(attachment.kind.rawValue, at: 5)
            try attachmentStatement.bind(attachment.data, at: 6)
            try attachmentStatement.bind(attachmentOrdinal, at: 7)
            _ = try attachmentStatement.step()
        }
    }

    private func deleteMessages(
        conversationID: UUID,
        using connection: SQLiteConnection
    ) throws {
        let statement = try connection.prepare(
            "DELETE FROM messages WHERE conversation_id = ?"
        )
        try statement.bind(conversationID.uuidString, at: 1)
        _ = try statement.step()
    }

    private func fetchMessages(
        conversationID: UUID,
        using connection: SQLiteConnection
    ) throws -> [ConversationMessage] {
        let statement = try connection.prepare(
            """
            SELECT id, role, content, created_at
            FROM messages
            WHERE conversation_id = ?
            ORDER BY ordinal ASC, id ASC
            """
        )
        try statement.bind(conversationID.uuidString, at: 1)
        var messages: [ConversationMessage] = []
        while try statement.step() == SQLITE_ROW {
            guard let rawID = statement.string(at: 0),
                  let id = UUID(uuidString: rawID),
                  let rawRole = statement.string(at: 1),
                  let role = ConversationMessageRole(rawValue: rawRole),
                  let content = statement.string(at: 2) else {
                throw SQLiteConversationRepositoryError.invalidStoredConversation
            }
            let attachments = try fetchAttachments(messageID: id, using: connection)
            messages.append(
                ConversationMessage(
                    id: id,
                    role: role,
                    content: content,
                    createdAt: Date(timeIntervalSince1970: statement.double(at: 3)),
                    attachments: attachments
                )
            )
        }
        return messages
    }

    private func fetchAttachments(
        messageID: UUID,
        using connection: SQLiteConnection
    ) throws -> [ChatAttachment] {
        let statement = try connection.prepare(
            """
            SELECT id, file_name, mime_type, kind, data
            FROM message_attachments
            WHERE message_id = ?
            ORDER BY ordinal ASC, id ASC
            """
        )
        try statement.bind(messageID.uuidString, at: 1)
        var attachments: [ChatAttachment] = []
        while try statement.step() == SQLITE_ROW {
            guard let rawID = statement.string(at: 0),
                  let id = UUID(uuidString: rawID),
                  let fileName = statement.string(at: 1),
                  let mimeType = statement.string(at: 2),
                  let rawKind = statement.string(at: 3),
                  let kind = AttachmentKind(rawValue: rawKind) else {
                throw SQLiteConversationRepositoryError.invalidStoredConversation
            }
            let attachment = ChatAttachment(
                id: id,
                fileName: fileName,
                mimeType: mimeType,
                kind: kind,
                data: statement.data(at: 4)
            )
            guard attachment.validationError == nil else {
                throw SQLiteConversationRepositoryError.invalidStoredConversation
            }
            attachments.append(attachment)
        }
        return attachments
    }

    private func allConversations() throws -> [Conversation] {
        try allConversations(using: requireConnection())
    }

    private func allConversations(using connection: SQLiteConnection) throws -> [Conversation] {
        let statement = try connection.prepare("SELECT id FROM conversations ORDER BY id ASC")
        var identifiers: [UUID] = []
        while try statement.step() == SQLITE_ROW {
            guard let rawID = statement.string(at: 0),
                  let id = UUID(uuidString: rawID) else {
                throw SQLiteConversationRepositoryError.invalidStoredConversation
            }
            identifiers.append(id)
        }
        return try identifiers.map { id in
            guard let conversation = try fetchConversation(id: id, using: connection) else {
                throw SQLiteConversationRepositoryError.invalidStoredConversation
            }
            return conversation
        }
    }

    private func fetchConversation(id: UUID, using connection: SQLiteConnection) throws -> Conversation? {
        let statement = try connection.prepare(
            "SELECT id, title, created_at, updated_at, message_count FROM conversations WHERE id = ?"
        )
        try statement.bind(id.uuidString, at: 1)
        guard try statement.step() == SQLITE_ROW,
              let rawID = statement.string(at: 0),
              let parsedID = UUID(uuidString: rawID),
              let title = statement.string(at: 1) else {
            return nil
        }
        let createdAt = Date(timeIntervalSince1970: statement.double(at: 2))
        let updatedAt = Date(timeIntervalSince1970: statement.double(at: 3))
        let expectedCount = statement.integer(at: 4)
        let messages = try fetchMessages(conversationID: parsedID, using: connection)
        let conversation = Conversation(
            id: parsedID,
            title: title,
            createdAt: createdAt,
            updatedAt: updatedAt,
            messages: messages
        )
        guard conversation.validationError == nil,
              messages.count == expectedCount else {
            throw SQLiteConversationRepositoryError.invalidStoredConversation
        }
        return conversation
    }
}
