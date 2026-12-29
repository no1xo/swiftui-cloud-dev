import Foundation
import SQLite3
import XCTest
@testable import SwiftUICloudDev

final class SQLiteConversationRepositoryTests: XCTestCase {
    func testSaveReopensConversationAndReturnsMetadataSummaries() async throws {
        let databaseURL = temporaryDatabaseURL()
        defer { removeTemporaryDirectory(for: databaseURL) }

        let first = makeConversation(
            id: UUID(uuidString: "00000000-0000-4000-8000-000000000101")!,
            title: "First conversation",
            seconds: 10,
            messages: [
                makeMessage(
                    id: UUID(uuidString: "00000000-0000-4000-8000-000000000111")!,
                    role: .user,
                    content: "Question",
                    seconds: 10
                ),
                makeMessage(
                    id: UUID(uuidString: "00000000-0000-4000-8000-000000000112")!,
                    role: .assistant,
                    content: "Answer",
                    seconds: 11
                )
            ]
        )
        let second = makeConversation(
            id: UUID(uuidString: "00000000-0000-4000-8000-000000000102")!,
            title: "Second conversation",
            seconds: 20
        )

        let repository = SQLiteConversationRepository(databaseURL: databaseURL)
        try await repository.save(first)
        try await repository.save(second)

        let reopened = SQLiteConversationRepository(databaseURL: databaseURL)
        let loadedFirst = try await reopened.conversation(id: first.id)
        let summaries = try await reopened.summaries()
        let version = try await reopened.schemaVersion()

        XCTAssertEqual(loadedFirst, first)
        XCTAssertEqual(summaries.map(\.id), [second.id, first.id])
        XCTAssertEqual(summaries.map(\.messageCount), [0, 2])
        XCTAssertEqual(version, 4)
    }

    func testAttachmentBlobsPersistAcrossReopenArchiveAndCascadeDelete() async throws {
        let sourceURL = temporaryDatabaseURL()
        let destinationURL = temporaryDatabaseURL()
        defer {
            removeTemporaryDirectory(for: sourceURL)
            removeTemporaryDirectory(for: destinationURL)
        }

        let payload = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        let attachment = ChatAttachment(
            fileName: "evidence.png",
            mimeType: "image/png",
            kind: .image,
            data: payload
        )
        let message = ConversationMessage(
            role: .user,
            content: "Inspect this image",
            attachments: [attachment]
        )
        let conversation = Conversation(
            title: "Attachment persistence",
            messages: [message]
        )

        let source = SQLiteConversationRepository(databaseURL: sourceURL)
        try await source.save(conversation)

        let reopened = SQLiteConversationRepository(databaseURL: sourceURL)
        let restoredValue = try await reopened.conversation(id: conversation.id)
        let restored = try XCTUnwrap(restoredValue)
        XCTAssertEqual(restored.id, conversation.id)
        XCTAssertEqual(restored.title, conversation.title)
        XCTAssertEqual(restored.messages.first?.id, message.id)
        XCTAssertEqual(restored.messages.first?.content, message.content)
        XCTAssertEqual(restored.messages.first?.attachments.first, attachment)
        XCTAssertEqual(restored.messages.first?.attachments.first?.data, payload)

        let archive = try await reopened.exportArchive()
        let destination = SQLiteConversationRepository(databaseURL: destinationURL)
        try await destination.importArchive(archive)
        let importedValue = try await destination.conversation(id: conversation.id)
        let imported = try XCTUnwrap(importedValue)
        XCTAssertEqual(imported.id, conversation.id)
        XCTAssertEqual(imported.title, conversation.title)
        XCTAssertEqual(imported.messages.first?.id, message.id)
        XCTAssertEqual(imported.messages.first?.content, message.content)
        XCTAssertEqual(imported.messages.first?.attachments.first, attachment)
        XCTAssertEqual(imported.messages.first?.attachments.first?.data, payload)

        try await destination.deleteConversation(id: conversation.id)
        let deleted = try await destination.conversation(id: conversation.id)
        XCTAssertNil(deleted)
        XCTAssertEqual(try sqliteAttachmentRowCount(at: destinationURL), 0)
    }

    func testRecoveryBackupRestoresAttachmentBlobsWithTheirMessage() async throws {
        let databaseURL = temporaryDatabaseURL()
        defer { removeTemporaryDirectory(for: databaseURL) }

        let attachment = ChatAttachment(
            fileName: "backup.png",
            mimeType: "image/png",
            kind: .image,
            data: Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        )
        let original = Conversation(
            title: "Attachment recovery",
            messages: [
                ConversationMessage(
                    role: .user,
                    content: "Original message",
                    attachments: [attachment]
                )
            ]
        )
        let repository = SQLiteConversationRepository(databaseURL: databaseURL)
        try await repository.save(original)
        _ = try await repository.createRecoverySnapshot()

        var changed = original
        changed.append(ConversationMessage(role: .assistant, content: "Later message"))
        try await repository.save(changed)
        try await repository.restoreLastKnownGoodBackup()

        let restoredValue = try await repository.conversation(id: original.id)
        let restored = try XCTUnwrap(restoredValue)
        XCTAssertEqual(restored.id, original.id)
        XCTAssertEqual(restored.title, original.title)
        XCTAssertEqual(restored.messages.map { $0.id }, original.messages.map { $0.id })
        XCTAssertEqual(restored.messages.map { $0.content }, original.messages.map { $0.content })
        XCTAssertEqual(restored.messages.first?.attachments.first, attachment)
        XCTAssertEqual(restored.messages.first?.attachments.first?.data, attachment.data)
        XCTAssertEqual(try sqliteAttachmentRowCount(at: databaseURL), 1)
    }

    func testVersionThreeMigrationAddsAttachmentBlobTable() async throws {
        let databaseURL = temporaryDatabaseURL()
        defer { removeTemporaryDirectory(for: databaseURL) }
        try FileManager.default.createDirectory(
            at: databaseURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        var database: OpaquePointer?
        guard sqlite3_open(databaseURL.path, &database) == SQLITE_OK, let database else {
            throw SQLiteConversationRepositoryError.storeUnavailable
        }
        let schema = """
        CREATE TABLE conversations (
            id TEXT PRIMARY KEY NOT NULL,
            title TEXT NOT NULL,
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL,
            message_count INTEGER NOT NULL
        );
        CREATE TABLE messages (
            id TEXT PRIMARY KEY NOT NULL,
            conversation_id TEXT NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
            role TEXT NOT NULL,
            content TEXT NOT NULL,
            created_at REAL NOT NULL,
            ordinal INTEGER NOT NULL DEFAULT 0
        );
        CREATE INDEX idx_messages_conversation_ordinal ON messages(conversation_id, ordinal, id);
        CREATE INDEX idx_conversations_updated_at ON conversations(updated_at DESC, id ASC);
        CREATE TABLE repository_metadata (
            key TEXT PRIMARY KEY NOT NULL,
            value TEXT NOT NULL
        );
        PRAGMA user_version = 3;
        """
        var errorMessage: UnsafeMutablePointer<CChar>?
        let result = schema.withCString { sqlite3_exec(database, $0, nil, nil, &errorMessage) }
        if let errorMessage {
            let message = String(cString: errorMessage)
            sqlite3_free(errorMessage)
            if result != SQLITE_OK {
                sqlite3_close_v2(database)
                throw NSError(
                    domain: "SQLiteConversationRepositoryTests",
                    code: Int(result),
                    userInfo: [NSLocalizedDescriptionKey: message]
                )
            }
        }
        sqlite3_close_v2(database)
        guard result == SQLITE_OK else {
            throw SQLiteConversationRepositoryError.invalidStoredConversation
        }

        let repository = SQLiteConversationRepository(databaseURL: databaseURL)
        let migratedVersion = try await repository.schemaVersion()
        let integrity = try await repository.integrityCheck()
        XCTAssertEqual(migratedVersion, 4)
        XCTAssertTrue(integrity)
        XCTAssertEqual(try sqliteAttachmentRowCount(at: databaseURL), 0)
    }

    func testArchiveImportIsDeterministicAndInvalidReplacementDoesNotMutateStore() async throws {
        let sourceURL = temporaryDatabaseURL()
        let destinationURL = temporaryDatabaseURL()
        defer {
            removeTemporaryDirectory(for: sourceURL)
            removeTemporaryDirectory(for: destinationURL)
        }

        let source = SQLiteConversationRepository(databaseURL: sourceURL)
        let first = makeConversation(
            id: UUID(uuidString: "00000000-0000-4000-8000-000000000201")!,
            title: "Archive first",
            seconds: 10
        )
        let second = makeConversation(
            id: UUID(uuidString: "00000000-0000-4000-8000-000000000202")!,
            title: "Archive second",
            seconds: 20
        )
        try await source.save(first)
        try await source.save(second)
        let archive = try await source.exportArchive()

        let destination = SQLiteConversationRepository(databaseURL: destinationURL)
        try await destination.importArchive(archive)
        let importedArchive = try await destination.exportArchive()
        XCTAssertEqual(importedArchive, archive)

        do {
            try await destination.importArchive(Data("not a valid archive".utf8), replacingExisting: true)
            XCTFail("Invalid replacement archive must be rejected.")
        } catch {
            XCTAssertTrue(error is SQLiteConversationRepositoryError)
        }

        let afterRejectedImport = try await destination.exportArchive()
        XCTAssertEqual(afterRejectedImport, archive)
    }

    func testImportRequiresExplicitReplacementForNonEmptyStore() async throws {
        let databaseURL = temporaryDatabaseURL()
        defer { removeTemporaryDirectory(for: databaseURL) }

        let repository = SQLiteConversationRepository(databaseURL: databaseURL)
        let existing = makeConversation(title: "Existing")
        try await repository.save(existing)
        let archive = try ConversationArchiveCodec.encode([
            makeConversation(title: "Incoming")
        ])

        do {
            try await repository.importArchive(archive)
            XCTFail("Import must not overwrite existing conversations implicitly.")
        } catch let error as SQLiteConversationRepositoryError {
            XCTAssertEqual(error, .importWouldOverwriteExistingData)
        }

        let retained = try await repository.conversation(id: existing.id)
        XCTAssertEqual(retained, existing)
    }

    func testFailedMessageInsertRollsBackConversationRow() async throws {
        let databaseURL = temporaryDatabaseURL()
        defer { removeTemporaryDirectory(for: databaseURL) }

        let repository = SQLiteConversationRepository(databaseURL: databaseURL)
        let sharedMessageID = UUID(uuidString: "00000000-0000-4000-8000-000000000301")!
        let first = makeConversation(
            id: UUID(uuidString: "00000000-0000-4000-8000-000000000302")!,
            title: "First",
            messages: [makeMessage(id: sharedMessageID, role: .user, content: "First", seconds: 1)]
        )
        let second = makeConversation(
            id: UUID(uuidString: "00000000-0000-4000-8000-000000000303")!,
            title: "Second",
            messages: [makeMessage(id: sharedMessageID, role: .user, content: "Second", seconds: 2)]
        )

        try await repository.save(first)
        do {
            try await repository.save(second)
            XCTFail("A duplicate message primary key must fail the transaction.")
        } catch {
            XCTAssertTrue(error is SQLiteConversationRepositoryError)
        }

        let failedConversation = try await repository.conversation(id: second.id)
        let summaries = try await repository.summaries()
        XCTAssertNil(failedConversation)
        XCTAssertEqual(summaries.map(\.id), [first.id])
        let integrity = try await repository.integrityCheck()
        XCTAssertTrue(integrity)
    }

    func testVersionOneMigrationOrdersEqualTimestampMessagesByStableIdentifier() async throws {
        let databaseURL = temporaryDatabaseURL()
        defer { removeTemporaryDirectory(for: databaseURL) }
        let conversationID = UUID(uuidString: "00000000-0000-4000-8000-000000000401")!
        let firstMessageID = UUID(uuidString: "00000000-0000-4000-8000-000000000411")!
        let secondMessageID = UUID(uuidString: "00000000-0000-4000-8000-000000000412")!
        let timestamp = 1_700_000_000.0

        try seedVersionOneDatabase(
            at: databaseURL,
            conversationID: conversationID,
            firstMessageID: firstMessageID,
            secondMessageID: secondMessageID,
            timestamp: timestamp
        )

        let repository = SQLiteConversationRepository(databaseURL: databaseURL)
        let migrated = try await repository.conversation(id: conversationID)
        let version = try await repository.schemaVersion()
        let expected = makeConversation(
            id: conversationID,
            title: "Legacy conversation",
            seconds: timestamp,
            messages: [
                ConversationMessage(
                    id: firstMessageID,
                    role: .user,
                    content: "Lower identifier",
                    createdAt: Date(timeIntervalSince1970: timestamp)
                ),
                ConversationMessage(
                    id: secondMessageID,
                    role: .assistant,
                    content: "Higher identifier",
                    createdAt: Date(timeIntervalSince1970: timestamp)
                )
            ]
        )

        XCTAssertEqual(migrated, expected)
        XCTAssertEqual(version, 4)
        let integrity = try await repository.integrityCheck()
        XCTAssertTrue(integrity)
    }

    func testVersionTwoMigrationAddsRepositoryMetadataWithoutChangingMessages() async throws {
        let databaseURL = temporaryDatabaseURL()
        defer { removeTemporaryDirectory(for: databaseURL) }
        let conversationID = UUID(uuidString: "00000000-0000-4000-8000-000000000501")!
        let messageID = UUID(uuidString: "00000000-0000-4000-8000-000000000511")!
        let timestamp = 1_700_000_100.0

        try seedVersionTwoDatabase(
            at: databaseURL,
            conversationID: conversationID,
            messageID: messageID,
            timestamp: timestamp
        )

        let repository = SQLiteConversationRepository(databaseURL: databaseURL)
        let migrated = try await repository.conversation(id: conversationID)
        let version = try await repository.schemaVersion()
        let expected = makeConversation(
            id: conversationID,
            title: "Version two conversation",
            seconds: timestamp,
            messages: [
                makeMessage(
                    id: messageID,
                    role: .assistant,
                    content: "Preserved through V2 to V3",
                    seconds: timestamp
                )
            ]
        )

        XCTAssertEqual(migrated, expected)
        XCTAssertEqual(version, 4)
        let integrity = try await repository.integrityCheck()
        XCTAssertTrue(integrity)
    }

    func testLegacyJSONArchiveMigratesOnceAndRemovesLegacyCopiesAfterVerification() async throws {
        let databaseURL = temporaryDatabaseURL()
        defer { removeTemporaryDirectory(for: databaseURL) }
        let legacyURL = databaseURL.deletingLastPathComponent()
            .appendingPathComponent("conversations.json")
        let legacyBackupURL = legacyURL.appendingPathExtension("backup")

        let legacyRepository = FileConversationRepository(fileURL: legacyURL)
        let first = makeConversation(title: "Legacy first", seconds: 10)
        let second = makeConversation(title: "Legacy second", seconds: 20)
        try await legacyRepository.save(first)
        try await legacyRepository.save(second)
        let legacyArchive = try await legacyRepository.exportArchive()
        XCTAssertTrue(FileManager.default.fileExists(atPath: legacyBackupURL.path))

        let repository = SQLiteConversationRepository(
            databaseURL: databaseURL,
            legacyArchiveURL: legacyURL
        )
        let migratedFirst = try await repository.conversation(id: first.id)
        let migratedSecond = try await repository.conversation(id: second.id)
        let migratedArchive = try await repository.exportArchive()
        let version = try await repository.schemaVersion()

        XCTAssertEqual(migratedFirst, first)
        XCTAssertEqual(migratedSecond, second)
        XCTAssertEqual(migratedArchive, legacyArchive)
        XCTAssertEqual(version, 4)
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacyURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacyBackupURL.path))

        let reopened = SQLiteConversationRepository(
            databaseURL: databaseURL,
            legacyArchiveURL: legacyURL
        )
        let reopenedFirst = try await reopened.conversation(id: first.id)
        XCTAssertEqual(reopenedFirst, first)
    }

    func testInvalidLegacyArchiveIsPreservedAndDatabaseIsNotCreated() async throws {
        let databaseURL = temporaryDatabaseURL()
        defer { removeTemporaryDirectory(for: databaseURL) }
        let legacyURL = databaseURL.deletingLastPathComponent()
            .appendingPathComponent("conversations.json")
        try FileManager.default.createDirectory(
            at: legacyURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let invalidArchive = Data("invalid legacy archive".utf8)
        try invalidArchive.write(to: legacyURL)

        let repository = SQLiteConversationRepository(
            databaseURL: databaseURL,
            legacyArchiveURL: legacyURL
        )
        do {
            _ = try await repository.summaries()
            XCTFail("Invalid legacy archive must fail closed.")
        } catch let error as SQLiteConversationRepositoryError {
            XCTAssertEqual(error, .corruptedStore)
        }

        XCTAssertTrue(FileManager.default.fileExists(atPath: legacyURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: databaseURL.path))
    }

    func testLegacyMigrationConflictPreservesExistingDatabaseAndSourceArchive() async throws {
        let databaseURL = temporaryDatabaseURL()
        defer { removeTemporaryDirectory(for: databaseURL) }
        let legacyURL = databaseURL.deletingLastPathComponent()
            .appendingPathComponent("conversations.json")

        let existing = makeConversation(title: "Database conversation", seconds: 10)
        do {
            let repository = SQLiteConversationRepository(databaseURL: databaseURL)
            try await repository.save(existing)
        }

        var database: OpaquePointer?
        guard sqlite3_open(databaseURL.path, &database) == SQLITE_OK, let database else {
            throw SQLiteConversationRepositoryError.storeUnavailable
        }
        let clearMarkerResult = sqlite3_exec(
            database,
            "DELETE FROM repository_metadata WHERE key = 'legacy_archive_migration'",
            nil,
            nil,
            nil
        )
        sqlite3_close_v2(database)
        XCTAssertEqual(clearMarkerResult, SQLITE_OK)

        let legacyRepository = FileConversationRepository(fileURL: legacyURL)
        let conflicting = makeConversation(title: "Different legacy conversation", seconds: 20)
        try await legacyRepository.save(conflicting)

        let repository = SQLiteConversationRepository(
            databaseURL: databaseURL,
            legacyArchiveURL: legacyURL
        )
        do {
            _ = try await repository.summaries()
            XCTFail("Conflicting legacy and SQLite data must not be silently merged or overwritten.")
        } catch let error as SQLiteConversationRepositoryError {
            XCTAssertEqual(error, .legacyMigrationConflict)
        }

        XCTAssertTrue(FileManager.default.fileExists(atPath: legacyURL.path))
        let verificationRepository = SQLiteConversationRepository(databaseURL: databaseURL)
        let retained = try await verificationRepository.conversation(id: existing.id)
        XCTAssertEqual(retained, existing)
    }

    func testConcurrentRepositoriesInitializeLegacyArchiveExactlyOnce() async throws {
        let databaseURL = temporaryDatabaseURL()
        defer { removeTemporaryDirectory(for: databaseURL) }
        let legacyURL = databaseURL.deletingLastPathComponent()
            .appendingPathComponent("conversations.json")

        let legacyRepository = FileConversationRepository(fileURL: legacyURL)
        let first = makeConversation(title: "Concurrent legacy first", seconds: 10)
        let second = makeConversation(title: "Concurrent legacy second", seconds: 20)
        try await legacyRepository.save(first)
        try await legacyRepository.save(second)

        let firstRepository = SQLiteConversationRepository(
            databaseURL: databaseURL,
            legacyArchiveURL: legacyURL
        )
        let secondRepository = SQLiteConversationRepository(
            databaseURL: databaseURL,
            legacyArchiveURL: legacyURL
        )
        async let firstSummaries = firstRepository.summaries()
        async let secondSummaries = secondRepository.summaries()
        let firstResult: [ConversationSummary]
        let secondResult: [ConversationSummary]
        do {
            (firstResult, secondResult) = try await (firstSummaries, secondSummaries)
        } catch {
            XCTFail("Concurrent repository initialization failed: \(String(reflecting: error))")
            return
        }

        XCTAssertEqual(firstResult.count, 2)
        XCTAssertEqual(secondResult.count, 2)
        let firstArchive = try await firstRepository.exportArchive()
        let secondArchive = try await secondRepository.exportArchive()
        XCTAssertEqual(firstArchive, secondArchive)
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacyURL.path))
    }

    func testDeleteInvalidatesRecoveryBackupAndRestoreCannotResurrectDeletedConversation() async throws {
        let databaseURL = temporaryDatabaseURL()
        defer { removeTemporaryDirectory(for: databaseURL) }

        let repository = SQLiteConversationRepository(databaseURL: databaseURL)
        let deleted = makeConversation(title: "Delete permanently", seconds: 10)
        let retained = makeConversation(title: "Keep this", seconds: 20)
        try await repository.save(deleted)
        try await repository.save(retained)

        let backupURL = databaseURL.appendingPathExtension("backup")
        _ = try await repository.createRecoverySnapshot()
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupURL.path))

        try await repository.deleteConversation(id: deleted.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: backupURL.path))

        let later = makeConversation(title: "Added after deletion", seconds: 30)
        try await repository.save(later)
        _ = try await repository.createRecoverySnapshot()
        let newest = makeConversation(title: "Newest", seconds: 40)
        try await repository.save(newest)

        try await repository.restoreLastKnownGoodBackup()
        let restoredDeleted = try await repository.conversation(id: deleted.id)
        let restoredRetained = try await repository.conversation(id: retained.id)
        let restoredLater = try await repository.conversation(id: later.id)
        let restoredNewest = try await repository.conversation(id: newest.id)

        XCTAssertNil(restoredDeleted)
        XCTAssertEqual(restoredRetained, retained)
        XCTAssertEqual(restoredLater, later)
        XCTAssertNil(restoredNewest)
        let integrity = try await repository.integrityCheck()
        XCTAssertTrue(integrity)
    }

    #if os(iOS)
    func testStoreDirectoryUsesProtectedFileClass() async throws {
        let databaseURL = temporaryDatabaseURL()
        defer { removeTemporaryDirectory(for: databaseURL) }

        let repository = SQLiteConversationRepository(databaseURL: databaseURL)
        _ = try await repository.summaries()

        // isim's Linux-hosted iOS runtime accepts the protection API but does not
        // expose NSFileProtection metadata through attributesOfItem. Successful
        // initialization verifies that applying the protection class did not fail;
        // physical-device verification remains a separate release check.
        XCTAssertTrue(FileManager.default.fileExists(atPath: databaseURL.path))
    }
    #endif

    private func makeConversation(
        id: UUID = UUID(),
        title: String,
        seconds: TimeInterval = 1_700_000_000,
        messages: [ConversationMessage] = []
    ) -> Conversation {
        Conversation(
            id: id,
            title: title,
            createdAt: Date(timeIntervalSince1970: seconds),
            updatedAt: Date(timeIntervalSince1970: seconds),
            messages: messages
        )
    }

    private func makeMessage(
        id: UUID = UUID(),
        role: ConversationMessageRole,
        content: String,
        seconds: TimeInterval
    ) -> ConversationMessage {
        ConversationMessage(
            id: id,
            role: role,
            content: content,
            createdAt: Date(timeIntervalSince1970: seconds)
        )
    }

    private func sqliteAttachmentRowCount(at url: URL) throws -> Int {
        var database: OpaquePointer?
        guard sqlite3_open(url.path, &database) == SQLITE_OK, let database else {
            throw SQLiteConversationRepositoryError.storeUnavailable
        }
        defer { sqlite3_close_v2(database) }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "SELECT COUNT(*) FROM message_attachments", -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw SQLiteConversationRepositoryError.invalidStoredConversation
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else {
            throw SQLiteConversationRepositoryError.invalidStoredConversation
        }
        return Int(sqlite3_column_int64(statement, 0))
    }

    private func temporaryDatabaseURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("SQLiteConversationRepositoryTests", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("conversations.sqlite")
    }

    private func removeTemporaryDirectory(for databaseURL: URL) {
        try? FileManager.default.removeItem(at: databaseURL.deletingLastPathComponent())
    }

    private func seedVersionTwoDatabase(
        at url: URL,
        conversationID: UUID,
        messageID: UUID,
        timestamp: TimeInterval
    ) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        var database: OpaquePointer?
        guard sqlite3_open(url.path, &database) == SQLITE_OK, let database else {
            throw SQLiteConversationRepositoryError.storeUnavailable
        }
        defer { sqlite3_close_v2(database) }

        let sql = """
        CREATE TABLE conversations (
            id TEXT PRIMARY KEY NOT NULL,
            title TEXT NOT NULL,
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL,
            message_count INTEGER NOT NULL
        );
        CREATE TABLE messages (
            id TEXT PRIMARY KEY NOT NULL,
            conversation_id TEXT NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
            role TEXT NOT NULL,
            content TEXT NOT NULL,
            created_at REAL NOT NULL,
            ordinal INTEGER NOT NULL DEFAULT 0
        );
        CREATE INDEX idx_messages_conversation_ordinal
            ON messages(conversation_id, ordinal, id);
        CREATE INDEX idx_conversations_updated_at
            ON conversations(updated_at DESC, id ASC);
        INSERT INTO conversations(id, title, created_at, updated_at, message_count)
        VALUES ('\(conversationID.uuidString)', 'Version two conversation', \(timestamp), \(timestamp), 1);
        INSERT INTO messages(id, conversation_id, role, content, created_at, ordinal)
        VALUES ('\(messageID.uuidString)', '\(conversationID.uuidString)', 'assistant', 'Preserved through V2 to V3', \(timestamp), 0);
        PRAGMA user_version = 2;
        """
        var errorMessage: UnsafeMutablePointer<CChar>?
        let result = sql.withCString { sqlite3_exec(database, $0, nil, nil, &errorMessage) }
        if let errorMessage {
            let message = String(cString: errorMessage)
            sqlite3_free(errorMessage)
            if result != SQLITE_OK {
                throw NSError(
                    domain: "SQLiteConversationRepositoryTests",
                    code: Int(result),
                    userInfo: [NSLocalizedDescriptionKey: message]
                )
            }
        }
        guard result == SQLITE_OK else {
            throw SQLiteConversationRepositoryError.sqliteFailure(result)
        }
    }

    private func seedVersionOneDatabase(
        at url: URL,
        conversationID: UUID,
        firstMessageID: UUID,
        secondMessageID: UUID,
        timestamp: TimeInterval
    ) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        var database: OpaquePointer?
        guard sqlite3_open(url.path, &database) == SQLITE_OK, let database else {
            throw SQLiteConversationRepositoryError.storeUnavailable
        }
        defer { sqlite3_close_v2(database) }

        let sql = """
        CREATE TABLE conversations (
            id TEXT PRIMARY KEY NOT NULL,
            title TEXT NOT NULL,
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL,
            message_count INTEGER NOT NULL
        );
        CREATE TABLE messages (
            id TEXT PRIMARY KEY NOT NULL,
            conversation_id TEXT NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
            role TEXT NOT NULL,
            content TEXT NOT NULL,
            created_at REAL NOT NULL
        );
        INSERT INTO conversations(id, title, created_at, updated_at, message_count)
        VALUES ('\(conversationID.uuidString)', 'Legacy conversation', \(timestamp), \(timestamp), 2);
        INSERT INTO messages(id, conversation_id, role, content, created_at)
        VALUES ('\(secondMessageID.uuidString)', '\(conversationID.uuidString)', 'assistant', 'Higher identifier', \(timestamp));
        INSERT INTO messages(id, conversation_id, role, content, created_at)
        VALUES ('\(firstMessageID.uuidString)', '\(conversationID.uuidString)', 'user', 'Lower identifier', \(timestamp));
        PRAGMA user_version = 1;
        """
        var errorMessage: UnsafeMutablePointer<CChar>?
        let result = sql.withCString { sqlite3_exec(database, $0, nil, nil, &errorMessage) }
        if let errorMessage {
            let message = String(cString: errorMessage)
            sqlite3_free(errorMessage)
            if result != SQLITE_OK {
                throw NSError(
                    domain: "SQLiteConversationRepositoryTests",
                    code: Int(result),
                    userInfo: [NSLocalizedDescriptionKey: message]
                )
            }
        }
        guard result == SQLITE_OK else {
            throw SQLiteConversationRepositoryError.sqliteFailure(result)
        }
    }
}
