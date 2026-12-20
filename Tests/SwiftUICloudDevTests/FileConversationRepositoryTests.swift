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

    func testDeleteRemovesConversationFromPersistentArchive() async throws {
        let fileURL = temporaryArchiveURL()
        defer { removeTemporaryDirectory(for: fileURL) }
        let repository = FileConversationRepository(fileURL: fileURL)
        let conversation = Conversation(title: "Delete me")

        try await repository.save(conversation)
        try await repository.deleteConversation(id: conversation.id)

        let reopenedRepository = FileConversationRepository(fileURL: fileURL)
        let deletedConversation = try await reopenedRepository.conversation(id: conversation.id)
        let remainingSummaries = try await reopenedRepository.summaries()
        XCTAssertNil(deletedConversation)
        XCTAssertTrue(remainingSummaries.isEmpty)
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
