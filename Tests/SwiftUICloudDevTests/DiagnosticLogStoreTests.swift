import XCTest
@testable import SwiftUICloudDev

@MainActor
final class DiagnosticLogStoreTests: XCTestCase {
    func testEntriesRemainInMemoryAndAreNotReloadedByAnotherStore() {
        let store = DiagnosticLogStore()
        store.record(.providerOperationFailed)

        XCTAssertEqual(store.entries.count, 1)
        XCTAssertEqual(store.entries.first?.event, .providerOperationFailed)

        let newSessionStore = DiagnosticLogStore()
        XCTAssertTrue(newSessionStore.entries.isEmpty)
    }

    func testClearRemovesInMemoryEntries() {
        let store = DiagnosticLogStore()
        store.record(.appLaunched)

        store.clear()

        XCTAssertTrue(store.entries.isEmpty)
        XCTAssertEqual(store.exportText, "")
    }

    func testExportProducesJSONLinesWithRecordedEvents() throws {
        let store = DiagnosticLogStore()
        store.record(.appLaunched)
        store.record(.chatRequestFailed)

        let lines = store.exportText.split(separator: "\n")
        XCTAssertEqual(lines.count, 2)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let exportedEntries = try lines.map {
            try decoder.decode(DiagnosticLogEntry.self, from: Data($0.utf8))
        }

        XCTAssertEqual(exportedEntries.map(\.event), [.appLaunched, .chatRequestFailed])
    }

    func testStoreRetainsOnlyMostRecentEntries() {
        let store = DiagnosticLogStore()
        for _ in 0..<250 {
            store.record(.appLaunched)
        }

        XCTAssertEqual(store.entries.count, 200)
    }
}
