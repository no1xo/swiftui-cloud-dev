import Foundation
import SQLite3
@testable import SwiftUICloudDev

private let sqlitePrototypeTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

private final class SQLitePrototypeStatement {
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
            sqlite3_bind_text(handle, index, $0, byteCount, sqlitePrototypeTransient)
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
                sqlitePrototypeTransient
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
        return String(decoding: buffer, as: UTF8.self)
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

    private static func failure(database: OpaquePointer, code: Int32) -> PersistencePrototypeError {
        let message = String(cString: sqlite3_errmsg(database))
        return .sqliteFailure(code, message)
    }
}

private final class SQLitePrototypeConnection {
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
            let message = database.map { String(cString: sqlite3_errmsg($0)) } ?? "Unable to open database."
            if let openedDatabase = database { sqlite3_close_v2(openedDatabase) }
            throw PersistencePrototypeError.sqliteFailure(result, message)
        }
        guard let database else {
            throw PersistencePrototypeError.sqliteFailure(SQLITE_ERROR, "SQLite open returned no handle.")
        }
        handle = database
        sqlite3_busy_timeout(database, 5_000)

        if configure {
            do {
                try execute("PRAGMA foreign_keys = ON")
                try execute("PRAGMA journal_mode = WAL")
                try execute("PRAGMA synchronous = FULL")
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
        guard let handle else { throw PersistencePrototypeError.storeUnavailable }
        var errorMessage: UnsafeMutablePointer<CChar>?
        let result = sql.withCString { sqlite3_exec(handle, $0, nil, nil, &errorMessage) }
        guard result == SQLITE_OK else {
            let message = errorMessage.map { String(cString: $0) }
                ?? String(cString: sqlite3_errmsg(handle))
            if let errorMessage { sqlite3_free(errorMessage) }
            throw PersistencePrototypeError.sqliteFailure(result, message)
        }
        if let errorMessage { sqlite3_free(errorMessage) }
    }

    func prepare(_ sql: String) throws -> SQLitePrototypeStatement {
        guard let handle else { throw PersistencePrototypeError.storeUnavailable }
        return try SQLitePrototypeStatement(database: handle, sql: sql)
    }

    func scalarInt(_ sql: String) throws -> Int {
        let statement = try prepare(sql)
        guard try statement.step() == SQLITE_ROW else {
            throw PersistencePrototypeError.invalidStoredConversation
        }
        return statement.integer(at: 0)
    }

    func integrityCheck() throws -> Bool {
        let statement = try prepare("PRAGMA integrity_check")
        guard try statement.step() == SQLITE_ROW else { return false }
        return statement.string(at: 0) == "ok"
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
        let destination = try SQLitePrototypeConnection(url: destinationURL, configure: false)
        guard let sourceHandle = handle, let destinationHandle = destination.handle else {
            throw PersistencePrototypeError.storeUnavailable
        }
        guard let backup = sqlite3_backup_init(destinationHandle, "main", sourceHandle, "main") else {
            throw PersistencePrototypeError.sqliteFailure(
                sqlite3_errcode(destinationHandle),
                String(cString: sqlite3_errmsg(destinationHandle))
            )
        }
        let stepResult = sqlite3_backup_step(backup, -1)
        let finishResult = sqlite3_backup_finish(backup)
        guard stepResult == SQLITE_DONE, finishResult == SQLITE_OK else {
            throw PersistencePrototypeError.sqliteFailure(
                finishResult == SQLITE_OK ? stepResult : finishResult,
                String(cString: sqlite3_errmsg(destinationHandle))
            )
        }
        try destination.close()
    }

    func close() throws {
        guard let handle else { return }
        let result = sqlite3_close_v2(handle)
        guard result == SQLITE_OK else {
            throw PersistencePrototypeError.sqliteFailure(
                result,
                String(cString: sqlite3_errmsg(handle))
            )
        }
        self.handle = nil
    }
}

private struct SQLitePrototypeInterruption: Error {}

actor SQLiteConversationRepositoryPrototype: PersistenceBackendPrototype {
    var backendName: String { "SQLite" }
    var recoveryStrategy: String {
        "SQLite online backup API, integrity_check, and closed-store file restoration."
    }

    private let storeDirectory: URL
    private let storeURL: URL
    private let backupURL: URL
    private var connection: SQLitePrototypeConnection?

    init(storeDirectory: URL) throws {
        self.storeDirectory = storeDirectory
        self.storeURL = storeDirectory.appendingPathComponent("SQLitePrototype.sqlite")
        self.backupURL = storeDirectory.appendingPathComponent("SQLitePrototype.backup")
        try FileManager.default.createDirectory(
            at: storeDirectory,
            withIntermediateDirectories: true
        )
        let newConnection = try SQLitePrototypeConnection(url: storeURL)
        connection = newConnection
        try Self.migrate(newConnection)
    }

    static func seedVersionOneStore(
        storeDirectory: URL,
        conversation: Conversation
    ) throws {
        try FileManager.default.createDirectory(
            at: storeDirectory,
            withIntermediateDirectories: true
        )
        let url = storeDirectory.appendingPathComponent("SQLitePrototype.sqlite")
        let connection = try SQLitePrototypeConnection(url: url)
        try createVersionOneSchema(in: connection)
        try connection.withTransaction {
            try insertVersionOne(conversation, into: connection)
            try connection.execute("PRAGMA user_version = 1")
        }
        try connection.close()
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
            throw PersistencePrototypeError.invalidStoredConversation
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
                throw PersistencePrototypeError.invalidStoredConversation
            }
            guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  title.utf8.count <= Conversation.maximumTitleBytes else {
                throw PersistencePrototypeError.invalidStoredConversation
            }
            let messageCount = statement.integer(at: 3)
            guard messageCount >= 0 else {
                throw PersistencePrototypeError.invalidStoredConversation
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
        guard conversation.validationError == nil else {
            throw PersistencePrototypeError.invalidStoredConversation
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
        if FileManager.default.fileExists(atPath: backupURL.path) {
            try FileManager.default.removeItem(at: backupURL)
        }
        try connection.withTransaction {
            try deleteMessages(conversationID: id, using: connection)
            let statement = try connection.prepare("DELETE FROM conversations WHERE id = ?")
            try statement.bind(id.uuidString, at: 1)
            _ = try statement.step()
        }
    }

    func exportArchive() async throws -> Data {
        try PersistencePrototypeArchive.encode(allConversations())
    }

    func importArchive(_ data: Data, replacingExisting: Bool) async throws {
        let imported = try PersistencePrototypeArchive.decode(data)
        let connection = try requireConnection()
        let existingCount = try connection.scalarInt("SELECT COUNT(*) FROM conversations")
        guard replacingExisting || existingCount == 0 else {
            throw PersistencePrototypeError.importWouldOverwrite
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
        }
    }

    func simulateInterruptedWrite(_ conversation: Conversation) async throws {
        let connection = try requireConnection()
        do {
            try connection.withTransaction {
                try insertConversationRow(conversation, into: connection)
                if let firstMessage = conversation.messages.first {
                    try insertMessage(
                        firstMessage,
                        conversationID: conversation.id,
                        ordinal: 0,
                        into: connection
                    )
                }
                throw SQLitePrototypeInterruption()
            }
        } catch is SQLitePrototypeInterruption {
            // The transaction helper has rolled back the partial aggregate.
        }
        guard try await self.conversation(id: conversation.id) == nil else {
            throw PersistencePrototypeError.invalidStoredConversation
        }
    }

    func recoverySnapshot() async throws -> Data {
        let connection = try requireConnection()
        try connection.backup(to: backupURL)
        return try Data(contentsOf: backupURL)
    }

    func recoverFromCorruption(using snapshot: Data) async throws {
        try? connection?.close()
        connection = nil
        try Data("corrupt-sqlite-store".utf8).write(to: storeURL, options: .atomic)

        do {
            let corrupted = try SQLitePrototypeConnection(url: storeURL)
            connection = corrupted
            _ = try corrupted.integrityCheck()
        } catch {
            connection = nil
        }

        connection = nil
        try FileManager.default.removeItem(at: storeDirectory)
        try FileManager.default.createDirectory(
            at: storeDirectory,
            withIntermediateDirectories: true
        )
        try snapshot.write(to: storeURL, options: .atomic)
        connection = try SQLitePrototypeConnection(url: storeURL)
        try Self.migrate(try requireConnection())
        guard try await integrityCheck() else {
            throw PersistencePrototypeError.invalidStoredConversation
        }
    }

    func integrityCheck() async throws -> Bool {
        guard try requireConnection().integrityCheck() else { return false }
        let conversations = try allConversations()
        return conversations.allSatisfy { $0.validationError == nil }
            && Set(conversations.map(\.id)).count == conversations.count
    }

    func schemaVersion() async throws -> Int {
        try requireConnection().scalarInt("PRAGMA user_version")
    }

    private func requireConnection() throws -> SQLitePrototypeConnection {
        guard let connection else { throw PersistencePrototypeError.storeUnavailable }
        return connection
    }

    private static func migrate(_ connection: SQLitePrototypeConnection) throws {
        var version = try connection.scalarInt("PRAGMA user_version")
        if version == 0 {
            try connection.withTransaction {
                try Self.createVersionOneSchema(in: connection)
                try connection.execute("PRAGMA user_version = 1")
            }
            version = 1
        }
        if version == 1 {
            try connection.withTransaction {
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
            }
            version = 2
        }
        guard version == 2 else {
            throw PersistencePrototypeError.unsupportedStoreVersion(version)
        }
    }

    private static func createVersionOneSchema(
        in connection: SQLitePrototypeConnection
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

    private static func insertVersionOne(
        _ conversation: Conversation,
        into connection: SQLitePrototypeConnection
    ) throws {
        let conversationStatement = try connection.prepare(
            "INSERT INTO conversations(id, title, created_at, updated_at, message_count) VALUES(?, ?, ?, ?, ?)"
        )
        try conversationStatement.bind(conversation.id.uuidString, at: 1)
        try conversationStatement.bind(conversation.title, at: 2)
        try conversationStatement.bind(conversation.createdAt.timeIntervalSince1970, at: 3)
        try conversationStatement.bind(conversation.updatedAt.timeIntervalSince1970, at: 4)
        try conversationStatement.bind(conversation.messages.count, at: 5)
        _ = try conversationStatement.step()

        for message in conversation.messages {
            let statement = try connection.prepare(
                "INSERT INTO messages(id, conversation_id, role, content, created_at) VALUES(?, ?, ?, ?, ?)"
            )
            try statement.bind(message.id.uuidString, at: 1)
            try statement.bind(conversation.id.uuidString, at: 2)
            try statement.bind(message.role.rawValue, at: 3)
            try statement.bind(message.content, at: 4)
            try statement.bind(message.createdAt.timeIntervalSince1970, at: 5)
            _ = try statement.step()
        }
    }

    private func insertConversationRow(
        _ conversation: Conversation,
        into connection: SQLitePrototypeConnection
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
        into connection: SQLitePrototypeConnection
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
    }

    private func deleteMessages(
        conversationID: UUID,
        using connection: SQLitePrototypeConnection
    ) throws {
        let statement = try connection.prepare(
            "DELETE FROM messages WHERE conversation_id = ?"
        )
        try statement.bind(conversationID.uuidString, at: 1)
        _ = try statement.step()
    }

    private func fetchMessages(
        conversationID: UUID,
        using connection: SQLitePrototypeConnection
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
                throw PersistencePrototypeError.invalidStoredConversation
            }
            messages.append(
                ConversationMessage(
                    id: id,
                    role: role,
                    content: content,
                    createdAt: Date(timeIntervalSince1970: statement.double(at: 3))
                )
            )
        }
        return messages
    }

    private func allConversations() throws -> [Conversation] {
        let connection = try requireConnection()
        let statement = try connection.prepare("SELECT id FROM conversations ORDER BY id ASC")
        var identifiers: [UUID] = []
        while try statement.step() == SQLITE_ROW {
            guard let rawID = statement.string(at: 0),
                  let id = UUID(uuidString: rawID) else {
                throw PersistencePrototypeError.invalidStoredConversation
            }
            identifiers.append(id)
        }
        return try identifiers.map { id in
            guard let conversation = try fetchConversation(id: id) else {
                throw PersistencePrototypeError.invalidStoredConversation
            }
            return conversation
        }
    }

    private func fetchConversation(id: UUID) throws -> Conversation? {
        let connection = try requireConnection()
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
            throw PersistencePrototypeError.invalidStoredConversation
        }
        return conversation
    }
}
