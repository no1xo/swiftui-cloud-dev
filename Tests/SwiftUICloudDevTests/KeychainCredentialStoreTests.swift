import XCTest
@testable import SwiftUICloudDev

final class KeychainCredentialStoreTests: XCTestCase {
    func testCredentialCanBeSavedReadUpdatedAndDeleted() throws {
        let store = KeychainCredentialStore(service: "KeychainCredentialStoreTests.\(UUID().uuidString)")
        let reference = UUID().uuidString
        defer { try? store.delete(reference: reference) }

        XCTAssertEqual(try store.save("first-secret", reference: reference), reference)
        XCTAssertEqual(try store.read(reference: reference), "first-secret")

        XCTAssertEqual(try store.save("rotated-secret", reference: reference), reference)
        XCTAssertEqual(try store.read(reference: reference), "rotated-secret")

        try store.delete(reference: reference)
        XCTAssertThrowsError(try store.read(reference: reference)) { error in
            XCTAssertEqual(error as? CredentialStoreError, .itemNotFound)
        }
    }

    func testEmptyCredentialIsRejected() {
        let store = KeychainCredentialStore(service: "KeychainCredentialStoreTests.\(UUID().uuidString)")
        XCTAssertThrowsError(try store.save("")) { error in
            XCTAssertEqual(error as? CredentialStoreError, .emptyCredential)
        }
    }

    func testDeletingMissingCredentialIsIdempotent() {
        let store = KeychainCredentialStore(service: "KeychainCredentialStoreTests.\(UUID().uuidString)")
        XCTAssertNoThrow(try store.delete(reference: UUID().uuidString))
    }
}
