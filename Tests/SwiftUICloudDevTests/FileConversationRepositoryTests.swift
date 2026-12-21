import XCTest
@testable import SwiftUICloudDev

final class FileConversationRepositoryTests: XCTestCase {
    func testConversationSurvivesRepositoryRecreation() async throws {
        let fileURL = temporaryArchiveURL()
        defer { removeTemporaryDirectory(for: fileURL) }

        let conversationID = UUID()
        let timestamp = Date(timeIntervalSince1970: 1_700_000_000)
        var conversation = Conversation(
            id: conversationID,
            title: "Persistent conversation",
            createdAt: timestamp
        )
        conversation.append(
            ConversationMessage(
                role: .user,
                content: "Persist this message",
                createdAt: timestamp.addingTimeInterval(10)
            )
        )

        try await FileConversationRepository(fileURL: fileURL).save(conversation)

        let reopenedRepository = FileConversationRepository(fileURL: fileURL)
        let restored = try await reopenedRepository.conversation(id: conversationID)
        XCTAssertEqual(restored, conversation)
    }

    func testSaveReplacesConversationAndSummariesAreNewestFirst() async throws {
        let fileURL = temporaryArchiveURL()
        defer { removeTemporaryDirectory(for: fileURL) }
        let repository = FileConversationRepository(fileURL: fileURL)

        let older = Conversation(
            id: UUID(),
            title: "Older",
            createdAt: Date(timeIntervalSince1970: 100)
        )
        let newer = Conversation(
            id: UUID(),
            title: "Newer",
            createdAt: Date(timeIntervalSince1970: 200)
        )
        try await repository.save(older)
        try await repository.save(newer)

        var updatedOlder = older
        updatedOlder.title = "Updated older"
        try await repository.save(updatedOlder)

        let summaries = try await repository.summaries()
        XCTAssertEqual(summaries.map(\.title), ["Newer", "Updated older"])
        let restoredOlder = try await repository.conversation(id: older.id)
        XCTAssertEqual(restoredOlder?.title, "Updated older")
    }

    func testDeleteCannotBeUndoneByRestoringPreDeletionBackup() async throws {
        let fileURL = temporaryArchiveURL()
        defer { removeTemporaryDirectory(for: fileURL) }
        let repository = FileConversationRepository(fileURL: fileURL)
        let deleted = Conversation(title: "Delete permanently")
        let retained = Conversation(title: "Keep this conversation")

        try await repository.save(deleted)
        try await repository.save(retained)
        let backupURL = fileURL.appendingPathExtension("backup")
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupURL.path))

        try await repository.deleteConversation(id: deleted.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: backupURL.path))

        let reopened = FileConversationRepository(fileURL: fileURL)
        let deletedRecord = try await reopened.conversation(id: deleted.id)
        let retainedRecord = try await reopened.conversation(id: retained.id)
        XCTAssertNil(deletedRecord)
        XCTAssertEqual(retainedRecord, retained)

        let later = Conversation(title: "A later conversation")
        try await reopened.save(later)
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupURL.path))
        try await reopened.restoreLastKnownGoodBackup()

        let restored = FileConversationRepository(fileURL: fileURL)
        let deletedAfterRestore = try await restored.conversation(id: deleted.id)
        let retainedAfterRestore = try await restored.conversation(id: retained.id)
        let laterAfterRestore = try await restored.conversation(id: later.id)
        XCTAssertNil(deletedAfterRestore)
        XCTAssertEqual(retainedAfterRestore, retained)
        XCTAssertNil(laterAfterRestore)
    }

    func testUnsupportedArchiveVersionFailsClosed() async throws {
        let fileURL = temporaryArchiveURL()
        defer { removeTemporaryDirectory(for: fileURL) }
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let data = Data(#"{"schemaVersion":99,"conversations":[]}"#.utf8)
        try data.write(to: fileURL)

        do {
            _ = try await FileConversationRepository(fileURL: fileURL).summaries()
            XCTFail("An unknown archive version must not be silently accepted.")
        } catch let error as FileConversationRepository.PersistenceError {
            XCTAssertEqual(error, .unsupportedSchemaVersion(99))
        }
    }

    func testCorruptedArchiveFailsClosed() async throws {
        let fileURL = temporaryArchiveURL()
        defer { removeTemporaryDirectory(for: fileURL) }
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("not-json".utf8).write(to: fileURL)

        do {
            _ = try await FileConversationRepository(fileURL: fileURL).summaries()
            XCTFail("Corrupted persistence data must not be treated as an empty store.")
        } catch let error as FileConversationRepository.PersistenceError {
            XCTAssertEqual(error, .corruptedArchive)
        }
    }

    private func temporaryArchiveURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("ConversationRepositoryTests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("conversations.json")
    }

    private func removeTemporaryDirectory(for fileURL: URL) {
        try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent())
    }
}


extension FileConversationRepositoryTests {
    func testExportImportRoundTripPreservesConversationData() async throws {
        let sourceURL = temporaryArchiveURL()
        let destinationURL = temporaryArchiveURL()
        defer {
            removeTemporaryDirectory(for: sourceURL)
            removeTemporaryDirectory(for: destinationURL)
        }

        let timestamp = Date(timeIntervalSince1970: 1_700_000_000)
        var conversation = Conversation(
            title: "Transfer round trip",
            createdAt: timestamp
        )
        conversation.append(
            ConversationMessage(
                role: .user,
                content: "Preserve Unicode: こんにちは — merhaba",
                createdAt: timestamp.addingTimeInterval(5)
            )
        )
        let source = FileConversationRepository(fileURL: sourceURL)
        try await source.save(conversation)
        let exported = try await source.exportArchive()

        let destination = FileConversationRepository(fileURL: destinationURL)
        try await destination.importArchive(exported)
        let restored = try await destination.conversation(id: conversation.id)
        XCTAssertEqual(restored, conversation)
    }

    func testImportDoesNotOverwriteExistingDataWithoutExplicitConsent() async throws {
        let fileURL = temporaryArchiveURL()
        let exportURL = temporaryArchiveURL()
        defer {
            removeTemporaryDirectory(for: fileURL)
            removeTemporaryDirectory(for: exportURL)
        }

        let existing = Conversation(title: "Keep existing")
        let incoming = Conversation(title: "Incoming")
        let incomingRepository = FileConversationRepository(fileURL: exportURL)
        try await incomingRepository.save(incoming)
        let archive = try await incomingRepository.exportArchive()

        let repository = FileConversationRepository(fileURL: fileURL)
        try await repository.save(existing)

        do {
            try await repository.importArchive(archive)
            XCTFail("Import must not silently replace existing conversations.")
        } catch let error as FileConversationRepository.PersistenceError {
            XCTAssertEqual(error, .importWouldOverwriteExistingData)
        }

        let preservedExisting = try await repository.conversation(id: existing.id)
        let absentIncoming = try await repository.conversation(id: incoming.id)
        XCTAssertEqual(preservedExisting, existing)
        XCTAssertNil(absentIncoming)
    }

    func testInvalidImportLeavesExistingArchiveUntouched() async throws {
        let fileURL = temporaryArchiveURL()
        defer { removeTemporaryDirectory(for: fileURL) }
        let repository = FileConversationRepository(fileURL: fileURL)
        let existing = Conversation(title: "Survives invalid import")
        try await repository.save(existing)

        do {
            try await repository.importArchive(Data("invalid".utf8), replacingExisting: true)
            XCTFail("Malformed imports must be rejected.")
        } catch let error as FileConversationRepository.PersistenceError {
            XCTAssertEqual(error, .corruptedArchive)
        }

        let restoredExisting = try await repository.conversation(id: existing.id)
        XCTAssertEqual(restoredExisting, existing)
    }

    func testExplicitImportReplacementReplacesEntireArchive() async throws {
        let destinationURL = temporaryArchiveURL()
        let sourceURL = temporaryArchiveURL()
        defer {
            removeTemporaryDirectory(for: destinationURL)
            removeTemporaryDirectory(for: sourceURL)
        }

        let oldConversation = Conversation(title: "Old")
        let newConversation = Conversation(title: "New")
        let source = FileConversationRepository(fileURL: sourceURL)
        try await source.save(newConversation)
        let archive = try await source.exportArchive()

        let destination = FileConversationRepository(fileURL: destinationURL)
        try await destination.save(oldConversation)
        try await destination.importArchive(archive, replacingExisting: true)

        let removedOld = try await destination.conversation(id: oldConversation.id)
        let restoredNew = try await destination.conversation(id: newConversation.id)
        XCTAssertNil(removedOld)
        XCTAssertEqual(restoredNew, newConversation)
    }
}

extension FileConversationRepositoryTests {
    func testExplicitBackupRecoveryRestoresLastKnownGoodArchive() async throws {
        let fileURL = temporaryArchiveURL()
        defer { removeTemporaryDirectory(for: fileURL) }

        let first = Conversation(title: "Last known good")
        let second = Conversation(title: "Latest write")
        let repository = FileConversationRepository(fileURL: fileURL)
        try await repository.save(first)
        try await repository.save(second)

        // The second successful write rotates the first valid archive to backup.
        try Data("corrupt-primary".utf8).write(to: fileURL)
        let reopenedRepository = FileConversationRepository(fileURL: fileURL)

        do {
            _ = try await reopenedRepository.summaries()
            XCTFail("Corrupt primary data must fail closed before explicit recovery.")
        } catch let error as FileConversationRepository.PersistenceError {
            XCTAssertEqual(error, .corruptedArchive)
        }

        try await reopenedRepository.restoreLastKnownGoodBackup()
        let restoredFirst = try await reopenedRepository.conversation(id: first.id)
        let missingSecond = try await reopenedRepository.conversation(id: second.id)
        XCTAssertEqual(restoredFirst, first)
        XCTAssertNil(missingSecond)
    }

    func testInvalidBackupDoesNotReplaceCorruptedPrimary() async throws {
        let fileURL = temporaryArchiveURL()
        defer { removeTemporaryDirectory(for: fileURL) }
        let backupURL = fileURL.appendingPathExtension("backup")
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let primaryData = Data("corrupt-primary".utf8)
        try primaryData.write(to: fileURL)
        try Data("corrupt-backup".utf8).write(to: backupURL)

        let repository = FileConversationRepository(fileURL: fileURL)
        do {
            try await repository.restoreLastKnownGoodBackup()
            XCTFail("An invalid backup must not be restored.")
        } catch let error as FileConversationRepository.PersistenceError {
            XCTAssertEqual(error, .corruptedArchive)
        }

        XCTAssertEqual(try Data(contentsOf: fileURL), primaryData)
    }
}

extension FileConversationRepositoryTests {
    func testBackupWriteFailurePreservesPrimaryArchiveAndLoadedRecords() async throws {
        let fileURL = temporaryArchiveURL()
        defer { removeTemporaryDirectory(for: fileURL) }

        let original = Conversation(title: "Primary remains authoritative")
        let attempted = Conversation(title: "Must not be committed")
        let repository = FileConversationRepository(fileURL: fileURL)
        try await repository.save(original)

        let primaryBeforeFailure = try Data(contentsOf: fileURL)
        let backupURL = fileURL.appendingPathExtension("backup")
        try FileManager.default.createDirectory(
            at: backupURL,
            withIntermediateDirectories: true
        )

        do {
            try await repository.save(attempted)
            XCTFail("A failed backup rotation must abort the primary write.")
        } catch let error as FileConversationRepository.PersistenceError {
            XCTAssertEqual(error, .writeFailed)
        }

        XCTAssertEqual(try Data(contentsOf: fileURL), primaryBeforeFailure)
        let inMemoryOriginal = try await repository.conversation(id: original.id)
        let inMemoryAttempted = try await repository.conversation(id: attempted.id)
        XCTAssertEqual(inMemoryOriginal, original)
        XCTAssertNil(inMemoryAttempted)

        let reopenedRepository = FileConversationRepository(fileURL: fileURL)
        let persistedOriginal = try await reopenedRepository.conversation(id: original.id)
        let persistedAttempted = try await reopenedRepository.conversation(id: attempted.id)
        XCTAssertEqual(persistedOriginal, original)
        XCTAssertNil(persistedAttempted)
    }
}

extension FileConversationRepositoryTests {
    func testBackupRecoveryReportsUnavailableWithoutChangingPrimary() async throws {
        let fileURL = temporaryArchiveURL()
        defer { removeTemporaryDirectory(for: fileURL) }

        let conversation = Conversation(title: "Primary remains intact")
        let repository = FileConversationRepository(fileURL: fileURL)
        try await repository.save(conversation)
        let primaryBeforeRecovery = try Data(contentsOf: fileURL)

        do {
            try await repository.restoreLastKnownGoodBackup()
            XCTFail("Recovery without a backup must report backupUnavailable.")
        } catch let error as FileConversationRepository.PersistenceError {
            XCTAssertEqual(error, .backupUnavailable)
        }

        XCTAssertEqual(try Data(contentsOf: fileURL), primaryBeforeRecovery)
        let restored = try await repository.conversation(id: conversation.id)
        XCTAssertEqual(restored, conversation)
    }
}

