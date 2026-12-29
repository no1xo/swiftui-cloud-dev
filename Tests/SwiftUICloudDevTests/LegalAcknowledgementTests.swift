import XCTest
@testable import SwiftUICloudDev

final class LegalAcknowledgementTests: XCTestCase {
    func testNoticeAcknowledgementAloneDoesNotCompleteOnboarding() {
        var record = LegalAcknowledgement()
        let date = Date(timeIntervalSince1970: 1_800_000_000)

        record.acknowledgeNotice(version: "notice-1", at: date)

        XCTAssertFalse(record.isComplete(
            currentNoticeVersion: "notice-1",
            currentTermsVersion: "terms-1"
        ))
        XCTAssertNil(record.acceptedTermsVersion)
        XCTAssertNil(record.termsAcceptedAt)
    }

    func testBothIndependentActionsCompleteCurrentVersions() {
        var record = LegalAcknowledgement()
        let date = Date(timeIntervalSince1970: 1_800_000_000)

        record.acknowledgeNotice(version: "notice-1", at: date)
        record.acceptTerms(version: "terms-1", at: date)

        XCTAssertTrue(record.isComplete(
            currentNoticeVersion: "notice-1",
            currentTermsVersion: "terms-1"
        ))
    }

    func testUpdatedDocumentVersionRequiresNewAction() {
        var record = LegalAcknowledgement()
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        record.acknowledgeNotice(version: "notice-1", at: date)
        record.acceptTerms(version: "terms-1", at: date)

        XCTAssertFalse(record.isComplete(
            currentNoticeVersion: "notice-2",
            currentTermsVersion: "terms-1"
        ))
        XCTAssertFalse(record.isComplete(
            currentNoticeVersion: "notice-1",
            currentTermsVersion: "terms-2"
        ))
    }

    func testClearRemovesBothRecords() {
        var record = LegalAcknowledgement()
        record.acknowledgeNotice(version: "notice-1")
        record.acceptTerms(version: "terms-1")

        record.clear()

        XCTAssertFalse(record.isComplete(
            currentNoticeVersion: "notice-1",
            currentTermsVersion: "terms-1"
        ))
        XCTAssertNil(record.noticeAcknowledgedAt)
        XCTAssertNil(record.termsAcceptedAt)
    }
}
