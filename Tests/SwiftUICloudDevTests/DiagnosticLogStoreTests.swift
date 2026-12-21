import XCTest
@testable import SwiftUICloudDev

@MainActor
final class DiagnosticLogStoreTests: XCTestCase {
    func testRecordsPersistAndReload() {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let file = directory.appendingPathComponent("diagnostics.jsonl")
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = DiagnosticLogStore(fileURL: file)
        store.record(.providerOperationFailed)
        XCTAssertEqual(store.entries.count, 1)
        XCTAssertEqual(store.entries.first?.event, .providerOperationFailed)

        let reloaded = DiagnosticLogStore(fileURL: file)
        XCTAssertEqual(reloaded.entries.count, 1)
        XCTAssertEqual(reloaded.entries.first?.event, .providerOperationFailed)
    }

    func testClearRemovesPersistedEntries() {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let file = directory.appendingPathComponent("diagnostics.jsonl")
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = DiagnosticLogStore(fileURL: file)
        store.record(.appLaunched)
        store.clear()
        XCTAssertTrue(store.entries.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }
}
