import Foundation
import XCTest
@testable import SwiftUICloudDev

final class PersistenceBackendPrototypeTests: XCTestCase {
    private enum BackendKind: CaseIterable {
        case swiftData
        case sqlite

        var label: String {
            switch self {
            case .swiftData: "SwiftData"
            case .sqlite: "SQLite"
            }
        }
    }

    func testPrototypeArchiveIsByteCompatibleWithLegacyFileRepository() async throws {
        let legacyDirectory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: legacyDirectory) }
        let legacyURL = legacyDirectory.appendingPathComponent("conversations.json")
        let legacy = FileConversationRepository(fileURL: legacyURL)
        let first = fixture(
            id: UUID(uuidString: "00000000-0000-4000-8000-000000000021")!,
            title: "Legacy first",
            messageCount: 3
        )
        let second = fixture(
            id: UUID(uuidString: "00000000-0000-4000-8000-000000000022")!,
            title: "Legacy second",
            messageCount: 2,
            base: Date(timeIntervalSince1970: 1_700_000_100)
        )

        try await legacy.save(first)
        try await legacy.save(second)
        let legacyArchive = try await legacy.exportArchive()
        let decoded = try PersistencePrototypeArchive.decode(legacyArchive)
        XCTAssertEqual(decoded, [first, second].sorted { $0.id.uuidString < $1.id.uuidString })

        for kind in BackendKind.allCases {
            let directory = temporaryDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let backend = try makeBackend(kind, directory: directory)
            try await backend.importArchive(legacyArchive, replacingExisting: false)
            let reexported = try await backend.exportArchive()
            XCTAssertEqual(
                reexported,
                legacyArchive,
                "\(kind.label) archive must remain byte-compatible with the existing file repository."
            )
        }
    }

    func testBothBackendsPassTheSamePersistenceContract() async throws {
        for kind in BackendKind.allCases {
            let sourceDirectory = temporaryDirectory()
            let destinationDirectory = temporaryDirectory()
            let crossBackendDirectory = temporaryDirectory()
            defer {
                try? FileManager.default.removeItem(at: sourceDirectory)
                try? FileManager.default.removeItem(at: destinationDirectory)
                try? FileManager.default.removeItem(at: crossBackendDirectory)
            }

            let source = try makeBackend(kind, directory: sourceDirectory)
            let destination = try makeBackend(kind, directory: destinationDirectory)
            let crossKind: BackendKind = kind == .swiftData ? .sqlite : .swiftData
            let crossBackend = try makeBackend(crossKind, directory: crossBackendDirectory)
            let first = fixture(
                id: UUID(uuidString: "00000000-0000-4000-8000-000000000001")!,
                title: "First conversation",
                messageCount: 3
            )
            let second = fixture(
                id: UUID(uuidString: "00000000-0000-4000-8000-000000000002")!,
                title: "Second conversation",
                messageCount: 2,
                base: Date(timeIntervalSince1970: 1_700_000_100)
            )

            try await source.save(first)
            try await source.save(second)

            let loadedFirst = try await source.conversation(id: first.id)
            XCTAssertEqual(loadedFirst, first, "\(kind.label) conversation round-trip")
            let summaries = try await source.summaries()
            XCTAssertEqual(summaries.count, 2)
            XCTAssertEqual(summaries.first?.messageCount, second.messages.count)

            let archive = try await source.exportArchive()
            let repeatedArchive = try await source.exportArchive()
            XCTAssertEqual(archive, repeatedArchive, "\(kind.label) export must be deterministic")

            try await destination.importArchive(archive, replacingExisting: false)
            let importedFirst = try await destination.conversation(id: first.id)
            XCTAssertEqual(importedFirst, first)

            try await crossBackend.importArchive(archive, replacingExisting: false)
            let crossImportedFirst = try await crossBackend.conversation(id: first.id)
            XCTAssertEqual(crossImportedFirst, first, "Portable archive must move from \(kind.label) to \(crossKind.label).")

            do {
                try await destination.importArchive(archive, replacingExisting: false)
                XCTFail("\(kind.label) import must not overwrite without explicit replacement.")
            } catch PersistencePrototypeError.importWouldOverwrite {
                // Expected.
            }

            let beforeInvalidImport = try await destination.exportArchive()
            do {
                try await destination.importArchive(Data("not-an-archive".utf8), replacingExisting: true)
                XCTFail("\(kind.label) must reject malformed import data.")
            } catch {
                // Expected; validation happens before store mutation.
            }
            let afterInvalidImport = try await destination.exportArchive()
            XCTAssertEqual(afterInvalidImport, beforeInvalidImport)

            let interrupted = fixture(
                id: UUID(uuidString: "00000000-0000-4000-8000-000000000003")!,
                title: "Interrupted write",
                messageCount: 2
            )
            try await destination.simulateInterruptedWrite(interrupted)
            let interruptedResult = try await destination.conversation(id: interrupted.id)
            XCTAssertNil(interruptedResult, "\(kind.label) must not expose an uncommitted aggregate.")

            let snapshot = try await source.recoverySnapshot()
            let localBackupURL = sourceDirectory.appendingPathComponent("SQLitePrototype.backup")
            if kind == .sqlite {
                XCTAssertTrue(FileManager.default.fileExists(atPath: localBackupURL.path))
            }
            try await source.recoverFromCorruption(using: snapshot)
            let recoveredFirst = try await source.conversation(id: first.id)
            let recoveredSecond = try await source.conversation(id: second.id)
            XCTAssertEqual(recoveredFirst, first, "\(kind.label) recovery must preserve messages and order.")
            XCTAssertEqual(recoveredSecond, second)

            if kind == .sqlite {
                _ = try await source.recoverySnapshot()
                XCTAssertTrue(FileManager.default.fileExists(atPath: localBackupURL.path))
            }
            try await source.deleteConversation(id: second.id)
            if kind == .sqlite {
                XCTAssertFalse(FileManager.default.fileExists(atPath: localBackupURL.path))
            }
            let deleted = try await source.conversation(id: second.id)
            XCTAssertNil(deleted)
            let isIntact = try await source.integrityCheck()
            XCTAssertTrue(isIntact, "\(kind.label) integrity check")
            let recoveryStrategy = await source.recoveryStrategy
            print("PERSISTENCE_RECOVERY backend=\(kind.label) strategy=\(recoveryStrategy)")
        }
    }

    func testBothBackendsMigrateVersionOneStoresToVersionTwo() async throws {
        for kind in BackendKind.allCases {
            let directory = temporaryDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let legacy = fixture(
                id: UUID(uuidString: "00000000-0000-4000-8000-000000000010")!,
                title: "Legacy conversation",
                messageCount: 4
            )

            switch kind {
            case .swiftData:
                try SwiftDataConversationRepositoryPrototype.seedVersionOneStore(
                    storeDirectory: directory,
                    conversation: legacy
                )
            case .sqlite:
                try SQLiteConversationRepositoryPrototype.seedVersionOneStore(
                    storeDirectory: directory,
                    conversation: legacy
                )
            }

            let migrated = try makeBackend(kind, directory: directory)
            let version = try await migrated.schemaVersion()
            XCTAssertEqual(version, 2, "\(kind.label) schema version")
            let restored = try await migrated.conversation(id: legacy.id)
            XCTAssertEqual(restored, legacy, "\(kind.label) migration must preserve legacy content and order.")
            let isIntact = try await migrated.integrityCheck()
            XCTAssertTrue(isIntact)
        }
    }

    func testBoundedPersistenceComparisonRecordsOperationalMetrics() async throws {
        for kind in BackendKind.allCases {
            let directory = temporaryDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let backend = try makeBackend(kind, directory: directory)
            let conversations = (0..<100).map { index in
                fixture(
                    id: UUID(),
                    title: "Benchmark conversation \(index)",
                    messageCount: 3,
                    base: Date(timeIntervalSince1970: 1_700_100_000 + Double(index * 10))
                )
            }

            let writeStart = ProcessInfo.processInfo.systemUptime
            for conversation in conversations {
                try await backend.save(conversation)
            }
            let writeMilliseconds = (ProcessInfo.processInfo.systemUptime - writeStart) * 1_000

            let summaryStart = ProcessInfo.processInfo.systemUptime
            let summaries = try await backend.summaries()
            let summaryMilliseconds = (ProcessInfo.processInfo.systemUptime - summaryStart) * 1_000
            XCTAssertEqual(summaries.count, conversations.count)

            let lookupStart = ProcessInfo.processInfo.systemUptime
            for conversation in conversations.prefix(10) {
                let loaded = try await backend.conversation(id: conversation.id)
                XCTAssertEqual(loaded, conversation)
            }
            let lookupMilliseconds = (ProcessInfo.processInfo.systemUptime - lookupStart) * 1_000

            let archive = try await backend.exportArchive()
            let storeBytes = directorySize(at: directory)
            print(
                "PERSISTENCE_METRIC backend=\(kind.label) records=100 messages=300 " +
                "save_ms=\(writeMilliseconds) summaries_ms=\(summaryMilliseconds) " +
                "lookup10_ms=\(lookupMilliseconds) archive_bytes=\(archive.count) " +
                "store_directory_bytes=\(storeBytes)"
            )
        }
    }

    private func makeBackend(
        _ kind: BackendKind,
        directory: URL
    ) throws -> any PersistenceBackendPrototype {
        switch kind {
        case .swiftData:
            return try SwiftDataConversationRepositoryPrototype(storeDirectory: directory)
        case .sqlite:
            return try SQLiteConversationRepositoryPrototype(storeDirectory: directory)
        }
    }

    private func fixture(
        id: UUID = UUID(),
        title: String,
        messageCount: Int,
        base: Date = Date(timeIntervalSince1970: 1_700_000_000)
    ) -> Conversation {
        let messages = (0..<messageCount).map { index in
            ConversationMessage(
                role: index.isMultiple(of: 2) ? .user : .assistant,
                content: "message-\(index)-\(title)",
                createdAt: base.addingTimeInterval(Double(index + 1))
            )
        }
        return Conversation(
            id: id,
            title: title,
            createdAt: base,
            updatedAt: messages.last?.createdAt ?? base,
            messages: messages
        )
    }

    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("PersistencePrototype-\(UUID().uuidString)", isDirectory: true)
    }

    private func directorySize(at directory: URL) -> Int {
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: [.fileSizeKey]
        ) else {
            return 0
        }
        var total = 0
        for case let fileURL as URL in enumerator {
            let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey])
            total += values?.fileSize ?? 0
        }
        return total
    }
}
