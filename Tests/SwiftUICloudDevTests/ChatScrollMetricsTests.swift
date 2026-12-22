import XCTest
@testable import SwiftUICloudDev

final class ChatScrollMetricsTests: XCTestCase {
    func testContentAtViewportBottomIsNearBottom() {
        let metrics = ChatScrollMetrics(
            contentHeight: 1_000,
            contentMinY: -400,
            viewportHeight: 600
        )

        XCTAssertEqual(metrics.distanceFromBottom, 0)
        XCTAssertTrue(metrics.isNearBottom)
    }

    func testReadingOlderMessagesIsNotNearBottom() {
        let metrics = ChatScrollMetrics(
            contentHeight: 1_000,
            contentMinY: -250,
            viewportHeight: 600
        )

        XCTAssertEqual(metrics.distanceFromBottom, 150)
        XCTAssertFalse(metrics.isNearBottom)
    }

    func testContentGrowthAtUnchangedOffsetPreservesPriorScrollIntent() {
        let previous = ChatScrollMetrics(
            contentHeight: 1_000,
            contentMinY: -400,
            viewportHeight: 600
        )
        let updated = ChatScrollMetrics(
            contentHeight: 1_080,
            contentMinY: -400,
            viewportHeight: 600
        )

        XCTAssertTrue(updated.preservesBottomProximity(from: previous))
    }

    func testUserScrollOrViewportResizeDoesNotPreservePriorIntent() {
        let previous = ChatScrollMetrics(
            contentHeight: 1_000,
            contentMinY: -400,
            viewportHeight: 600
        )
        let scrolled = ChatScrollMetrics(
            contentHeight: 1_000,
            contentMinY: -300,
            viewportHeight: 600
        )
        let resized = ChatScrollMetrics(
            contentHeight: 1_000,
            contentMinY: -400,
            viewportHeight: 500
        )

        XCTAssertFalse(scrolled.preservesBottomProximity(from: previous))
        XCTAssertFalse(resized.preservesBottomProximity(from: previous))
    }
}
