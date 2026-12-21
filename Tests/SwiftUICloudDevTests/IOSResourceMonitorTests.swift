import XCTest
@testable import SwiftUICloudDev

final class IOSResourceMonitorTests: XCTestCase {
    func testSnapshotReturnsInjectedLiveResourceValues() async {
        let monitor = IOSResourceMonitor(
            memoryProvider: { 4_000_000_000 },
            storageProvider: { 20_000_000_000 },
            thermalProvider: { .fair },
            lowPowerModeProvider: { true }
        )

        let snapshot = await monitor.snapshot()

        XCTAssertEqual(snapshot.availableMemoryBytes, 4_000_000_000)
        XCTAssertEqual(snapshot.availableStorageBytes, 20_000_000_000)
        XCTAssertEqual(snapshot.thermalCondition, .fair)
        XCTAssertTrue(snapshot.isLowPowerModeEnabled)
    }

    func testUnavailableResourceValuesRemainUnknown() async {
        let monitor = IOSResourceMonitor(
            memoryProvider: { nil },
            storageProvider: { nil },
            thermalProvider: { .unknown },
            lowPowerModeProvider: { false }
        )

        let snapshot = await monitor.snapshot()

        XCTAssertNil(snapshot.availableMemoryBytes)
        XCTAssertNil(snapshot.availableStorageBytes)
        XCTAssertEqual(snapshot.thermalCondition, .unknown)
        XCTAssertFalse(snapshot.isLowPowerModeEnabled)
    }

    func testThermalStateChangesAreForwardedFromInjectedProvider() async {
        let monitor = IOSResourceMonitor(
            memoryProvider: { 1_000 },
            storageProvider: { 2_000 },
            thermalProvider: { .nominal },
            lowPowerModeProvider: { false },
            thermalChangesProvider: {
                AsyncStream { continuation in
                    continuation.yield(.serious)
                    continuation.yield(.critical)
                    continuation.finish()
                }
            }
        )

        var changes: [ResourceThermalCondition] = []
        for await condition in monitor.thermalStateChanges() {
            changes.append(condition)
        }

        XCTAssertEqual(changes, [.serious, .critical])
    }

    func testDefaultThermalStreamImmediatelyEmitsCurrentCondition() async {
        let monitor = IOSResourceMonitor()
        let receivedInitialCondition = expectation(
            description: "Thermal stream immediately emits the current device condition."
        )
        let stream = monitor.thermalStateChanges()
        let consumer = Task {
            var iterator = stream.makeAsyncIterator()
            if await iterator.next() != nil {
                receivedInitialCondition.fulfill()
            }
        }

        await fulfillment(of: [receivedInitialCondition], timeout: 1)
        consumer.cancel()
    }

    func testCriticalThermalConditionIsPreserved() async {
        let monitor = IOSResourceMonitor(
            memoryProvider: { 1_000 },
            storageProvider: { 2_000 },
            thermalProvider: { .critical },
            lowPowerModeProvider: { false }
        )

        let snapshot = await monitor.snapshot()

        XCTAssertEqual(snapshot.thermalCondition, .critical)
    }
}
