import XCTest
@testable import SwiftUICloudDev

final class ModelResourceAssessmentTests: XCTestCase {
    private let profile = ModelRuntimeProfile(
        weightsBytes: 1_000,
        keyValueCacheBytes: 200,
        computeBufferBytes: 100,
        runtimeOverheadBytes: 100
    )

    func testInsufficientStorageBlocksDownload() {
        let assessment = ModelResourceAssessment.evaluate(
            downloadBytes: 1_000,
            availableStorageBytes: 100,
            runtimeProfile: profile,
            availableAppMemoryBytes: 10_000
        )

        XCTAssertEqual(assessment.status, .insufficientStorage)
        XCTAssertFalse(assessment.canDownload)
        XCTAssertFalse(assessment.canAttemptInference)
    }

    func testUnknownRuntimeProfileCannotBeMarkedSafe() {
        let assessment = ModelResourceAssessment.evaluate(
            downloadBytes: 1_000,
            availableStorageBytes: 2_000_000_000,
            runtimeProfile: nil,
            availableAppMemoryBytes: 10_000
        )

        XCTAssertEqual(assessment.status, .cannotVerifyMemory)
        XCTAssertFalse(assessment.canAttemptInference)
    }

    func testInsufficientAvailableMemoryBlocksInference() {
        let assessment = ModelResourceAssessment.evaluate(
            downloadBytes: 1_000,
            availableStorageBytes: 2_000_000_000,
            runtimeProfile: profile,
            availableAppMemoryBytes: 1_000
        )

        XCTAssertEqual(assessment.status, .insufficientMemory)
        XCTAssertFalse(assessment.canAttemptInference)
    }

    func testMemoryWithinSafetyBudgetIsReady() {
        let assessment = ModelResourceAssessment.evaluate(
            downloadBytes: 1_000,
            availableStorageBytes: 2_000_000_000,
            runtimeProfile: profile,
            availableAppMemoryBytes: 10_000
        )

        XCTAssertEqual(assessment.status, .ready)
        XCTAssertTrue(assessment.canDownload)
        XCTAssertTrue(assessment.canAttemptInference)
    }

    func testNearMemoryLimitProducesCaution() {
        let assessment = ModelResourceAssessment.evaluate(
            downloadBytes: 1_000,
            availableStorageBytes: 2_000_000_000,
            runtimeProfile: profile,
            availableAppMemoryBytes: 1_800
        )

        XCTAssertEqual(assessment.status, .caution)
        XCTAssertTrue(assessment.canAttemptInference)
    }
}
