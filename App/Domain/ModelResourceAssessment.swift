import Foundation

struct ModelRuntimeProfile: Codable, Equatable, Sendable {
    /// Resident model weights, not the compressed/download file size.
    let weightsBytes: UInt64
    let keyValueCacheBytes: UInt64
    let computeBufferBytes: UInt64
    let runtimeOverheadBytes: UInt64

    var estimatedPeakBytes: UInt64? {
        let values = [
            weightsBytes,
            keyValueCacheBytes,
            computeBufferBytes,
            runtimeOverheadBytes
        ]
        return values.reduce(UInt64(0)) { partial, value in
            let (sum, overflow) = partial.addingReportingOverflow(value)
            return overflow ? UInt64.max : sum
        }
    }
}

enum ModelResourceStatus: Equatable, Sendable {
    case ready
    case caution
    case insufficientStorage
    case insufficientMemory
    case cannotVerifyMemory
}

struct ModelResourceAssessment: Equatable, Sendable {
    static let storageReserveBytes: UInt64 = 512 * 1_024 * 1_024
    static let memoryBudgetFraction = 0.70

    let requiredStorageBytes: UInt64
    let availableStorageBytes: UInt64
    let estimatedPeakMemoryBytes: UInt64?
    let safeMemoryBudgetBytes: UInt64?
    let status: ModelResourceStatus

    var canDownload: Bool {
        availableStorageBytes >= requiredStorageBytes
    }

    var canAttemptInference: Bool {
        status == .ready || status == .caution
    }

    /// Evaluates an already-installed local model; download/storage reserve is not relevant.
    static func evaluateInference(
        runtimeProfile: ModelRuntimeProfile?,
        availableAppMemoryBytes: UInt64?
    ) -> ModelResourceAssessment {
        guard let runtimeProfile,
              let availableAppMemoryBytes,
              let estimatedPeak = runtimeProfile.estimatedPeakBytes else {
            return ModelResourceAssessment(
                requiredStorageBytes: 0,
                availableStorageBytes: 0,
                estimatedPeakMemoryBytes: runtimeProfile?.estimatedPeakBytes,
                safeMemoryBudgetBytes: availableAppMemoryBytes.map {
                    UInt64(Double($0) * memoryBudgetFraction)
                },
                status: .cannotVerifyMemory
            )
        }

        let safeBudget = UInt64(Double(availableAppMemoryBytes) * memoryBudgetFraction)
        let status: ModelResourceStatus
        if estimatedPeak > availableAppMemoryBytes {
            status = .insufficientMemory
        } else if estimatedPeak > safeBudget {
            status = .caution
        } else {
            status = .ready
        }

        return ModelResourceAssessment(
            requiredStorageBytes: 0,
            availableStorageBytes: 0,
            estimatedPeakMemoryBytes: estimatedPeak,
            safeMemoryBudgetBytes: safeBudget,
            status: status
        )
    }

    static func evaluate(
        downloadBytes: UInt64,
        availableStorageBytes: UInt64,
        runtimeProfile: ModelRuntimeProfile?,
        availableAppMemoryBytes: UInt64?
    ) -> ModelResourceAssessment {
        let (storageWithReserve, overflow) =
            downloadBytes.addingReportingOverflow(storageReserveBytes)
        let requiredStorage = overflow ? UInt64.max : storageWithReserve

        guard availableStorageBytes >= requiredStorage else {
            return ModelResourceAssessment(
                requiredStorageBytes: requiredStorage,
                availableStorageBytes: availableStorageBytes,
                estimatedPeakMemoryBytes: runtimeProfile?.estimatedPeakBytes,
                safeMemoryBudgetBytes: availableAppMemoryBytes.map {
                    UInt64(Double($0) * memoryBudgetFraction)
                },
                status: .insufficientStorage
            )
        }

        guard let runtimeProfile,
              let availableAppMemoryBytes,
              let estimatedPeak = runtimeProfile.estimatedPeakBytes else {
            return ModelResourceAssessment(
                requiredStorageBytes: requiredStorage,
                availableStorageBytes: availableStorageBytes,
                estimatedPeakMemoryBytes: runtimeProfile?.estimatedPeakBytes,
                safeMemoryBudgetBytes: availableAppMemoryBytes.map {
                    UInt64(Double($0) * memoryBudgetFraction)
                },
                status: .cannotVerifyMemory
            )
        }

        let safeBudget = UInt64(Double(availableAppMemoryBytes) * memoryBudgetFraction)
        let status: ModelResourceStatus

        if estimatedPeak > availableAppMemoryBytes {
            status = .insufficientMemory
        } else if estimatedPeak > safeBudget {
            status = .caution
        } else {
            status = .ready
        }

        return ModelResourceAssessment(
            requiredStorageBytes: requiredStorage,
            availableStorageBytes: availableStorageBytes,
            estimatedPeakMemoryBytes: estimatedPeak,
            safeMemoryBudgetBytes: safeBudget,
            status: status
        )
    }
}
