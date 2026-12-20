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

    func testInferenceAssessmentDoesNotApplyDownloadReserveToInstalledModel() {
        let assessment = ModelResourceAssessment.evaluateInference(
            runtimeProfile: profile,
            availableAppMemoryBytes: 10_000
        )

        XCTAssertEqual(assessment.status, .ready)
        XCTAssertEqual(assessment.requiredStorageBytes, 0)
        XCTAssertTrue(assessment.canAttemptInference)
    }

    func testInferenceAssessmentFailsClosedWhenMemoryCannotBeVerified() {
        let assessment = ModelResourceAssessment.evaluateInference(
            runtimeProfile: nil,
            availableAppMemoryBytes: 10_000
        )

        XCTAssertEqual(assessment.status, .cannotVerifyMemory)
        XCTAssertFalse(assessment.canAttemptInference)
    }

    func testInferenceAssessmentRejectsPeakMemoryAboveAvailableMemory() {
        let oversized = ModelRuntimeProfile(
            weightsBytes: 9_000,
            keyValueCacheBytes: 2_000,
            computeBufferBytes: 0,
            runtimeOverheadBytes: 0
        )
        let assessment = ModelResourceAssessment.evaluateInference(
            runtimeProfile: oversized,
            availableAppMemoryBytes: 10_000
        )

        XCTAssertEqual(assessment.status, .insufficientMemory)
        XCTAssertFalse(assessment.canAttemptInference)
    }

    func testRuntimeProfileOverflowCannotBeTreatedAsKnownMemoryEstimate() {
        let overflowing = ModelRuntimeProfile(
            weightsBytes: UInt64.max,
            keyValueCacheBytes: 1,
            computeBufferBytes: 0,
            runtimeOverheadBytes: 0
        )

        XCTAssertNil(overflowing.estimatedPeakBytes)

        let assessment = ModelResourceAssessment.evaluateInference(
            runtimeProfile: overflowing,
            availableAppMemoryBytes: UInt64.max
        )
        XCTAssertEqual(assessment.status, .cannotVerifyMemory)
        XCTAssertFalse(assessment.canAttemptInference)
    }

    func testDownloadSizeOverflowCannotPassEvenWhenAvailableStorageIsMaximum() {
        let assessment = ModelResourceAssessment.evaluate(
            downloadBytes: UInt64.max,
            availableStorageBytes: UInt64.max,
            runtimeProfile: profile,
            availableAppMemoryBytes: 10_000
        )

        XCTAssertEqual(assessment.requiredStorageBytes, UInt64.max)
        XCTAssertEqual(assessment.status, .insufficientStorage)
        XCTAssertFalse(assessment.canDownload)
    }
}
