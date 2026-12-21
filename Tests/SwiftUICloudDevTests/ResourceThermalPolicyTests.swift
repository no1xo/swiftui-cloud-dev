import XCTest
@testable import SwiftUICloudDev

final class ResourceThermalPolicyTests: XCTestCase {
    func testLocalInferenceAllowedAtNominalAndFairThermalStates() {
        for condition in [ResourceThermalCondition.nominal, .fair] {
            XCTAssertTrue(
                ResourceThermalPolicy.allowsNewInference(
                    workload: .localInference,
                    condition: condition
                ),
                "Local inference should be admitted at \(condition.rawValue)."
            )
        }
    }

    func testLocalInferenceDeferredAtSeriousCriticalAndUnknownThermalStates() {
        for condition in [
            ResourceThermalCondition.serious,
            .critical,
            .unknown
        ] {
            XCTAssertFalse(
                ResourceThermalPolicy.allowsNewInference(
                    workload: .localInference,
                    condition: condition
                ),
                "Local inference must fail closed at \(condition.rawValue)."
            )
        }
    }

    func testOnlyCriticalThermalStateCancelsActiveLocalInference() {
        XCTAssertFalse(ResourceThermalPolicy.shouldCancelActiveLocalInference(condition: .nominal))
        XCTAssertFalse(ResourceThermalPolicy.shouldCancelActiveLocalInference(condition: .fair))
        XCTAssertFalse(ResourceThermalPolicy.shouldCancelActiveLocalInference(condition: .serious))
        XCTAssertTrue(ResourceThermalPolicy.shouldCancelActiveLocalInference(condition: .critical))
        XCTAssertFalse(ResourceThermalPolicy.shouldCancelActiveLocalInference(condition: .unknown))
    }

    func testRemoteInferenceIsNotBlockedByLocalThermalAdmissionPolicy() {
        for condition in [
            ResourceThermalCondition.nominal,
            .fair,
            .serious,
            .critical,
            .unknown
        ] {
            XCTAssertTrue(
                ResourceThermalPolicy.allowsNewInference(
                    workload: .remoteInference,
                    condition: condition
                ),
                "Remote inference should remain available at \(condition.rawValue)."
            )
        }
    }
}
