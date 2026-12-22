import XCTest
@testable import SwiftUICloudDev

@MainActor
final class AssistantStreamPumpTests: XCTestCase {
    func testCoalescesDeltasOnThePeriodicFlush() async {
        let didFlush = expectation(description: "buffered text is published")
        var batches: [String] = []
        let pump = AssistantStreamPump { text in
            batches.append(text)
            didFlush.fulfill()
        }

        pump.start()
        pump.append("A")
        pump.append(" deterministic")
        pump.append(" stream")

        await fulfillment(of: [didFlush], timeout: 1.0)
        XCTAssertEqual(batches, ["A deterministic stream"])
        pump.finish()
    }

    func testFinishFlushesTrailingTextImmediatelyAndIsIdempotent() {
        var batches: [String] = []
        let pump = AssistantStreamPump { batches.append($0) }

        pump.append("final")
        pump.finish()
        pump.finish()

        XCTAssertEqual(batches, ["final"])
    }

    func testMainActorCanScheduleWorkWhileStreamPumpIsWaiting() async {
        let heartbeat = expectation(description: "main actor remains schedulable")
        let pump = AssistantStreamPump { _ in }
        pump.start()
        pump.append("pending")

        Task { @MainActor in heartbeat.fulfill() }
        await fulfillment(of: [heartbeat], timeout: 1.0)
        pump.finish()
    }
}
