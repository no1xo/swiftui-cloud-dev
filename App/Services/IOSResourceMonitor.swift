import Foundation
import os

/// Reads live resource signals from the current iOS process and device volume.
/// Providers are injectable so the application contract can be tested without
/// depending on the host machine's current resource state.
struct IOSResourceMonitor: ResourceMonitoring {
    private let memoryProvider: @Sendable () -> UInt64?
    private let storageProvider: @Sendable () -> UInt64?
    private let thermalProvider: @Sendable () -> ResourceThermalCondition
    private let lowPowerModeProvider: @Sendable () -> Bool
    private let thermalChangesProvider: @Sendable () -> AsyncStream<ResourceThermalCondition>

    init(
        memoryProvider: @escaping @Sendable () -> UInt64? = {
            Self.readAvailableMemoryBytes()
        },
        storageProvider: @escaping @Sendable () -> UInt64? = {
            Self.readAvailableStorageBytes()
        },
        thermalProvider: @escaping @Sendable () -> ResourceThermalCondition = {
            Self.readThermalCondition()
        },
        lowPowerModeProvider: @escaping @Sendable () -> Bool = {
            ProcessInfo.processInfo.isLowPowerModeEnabled
        },
        thermalChangesProvider: @escaping @Sendable () -> AsyncStream<ResourceThermalCondition> = {
            Self.observeThermalChanges()
        }
    ) {
        self.memoryProvider = memoryProvider
        self.storageProvider = storageProvider
        self.thermalProvider = thermalProvider
        self.lowPowerModeProvider = lowPowerModeProvider
        self.thermalChangesProvider = thermalChangesProvider
    }

    func thermalStateChanges() -> AsyncStream<ResourceThermalCondition> {
        thermalChangesProvider()
    }

    func snapshot() async -> ResourceSnapshot {
        ResourceSnapshot(
            availableMemoryBytes: memoryProvider(),
            availableStorageBytes: storageProvider(),
            thermalCondition: thermalProvider(),
            isLowPowerModeEnabled: lowPowerModeProvider()
        )
    }

    /// Returns memory currently available to this process, not total device RAM.
    /// A zero result is treated as unavailable rather than as a valid estimate.
    private static func readAvailableMemoryBytes() -> UInt64? {
        let availableBytes = os_proc_available_memory()
        guard availableBytes > 0 else { return nil }
        return UInt64(availableBytes)
    }

    /// Uses the important-usage capacity estimate for the volume containing
    /// the app sandbox. Negative or unavailable values fail closed to nil.
    private static func readAvailableStorageBytes() -> UInt64? {
        let containerURL = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        guard let values = try? containerURL.resourceValues(
            forKeys: [.volumeAvailableCapacityForImportantUsageKey]
        ),
        let capacity = values.volumeAvailableCapacityForImportantUsage,
        capacity > 0 else {
            return nil
        }
        return UInt64(capacity)
    }

    /// Emits thermal-state transitions from the public ProcessInfo notification.
    /// The observer is removed as soon as the consumer cancels its stream.
    private static func observeThermalChanges() -> AsyncStream<ResourceThermalCondition> {
        AsyncStream { continuation in
            let center = NotificationCenter.default
            let observer = center.addObserver(
                forName: ProcessInfo.thermalStateDidChangeNotification,
                object: nil,
                queue: nil
            ) { _ in
                continuation.yield(readThermalCondition())
            }
            // Seed the stream with the current state so an already-hot device
            // cannot begin inference without the thermal watcher knowing it.
            continuation.yield(readThermalCondition())
            continuation.onTermination = { @Sendable _ in
                center.removeObserver(observer)
            }
        }
    }

    private static func readThermalCondition() -> ResourceThermalCondition {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal:
            return .nominal
        case .fair:
            return .fair
        case .serious:
            return .serious
        case .critical:
            return .critical
        @unknown default:
            return .unknown
        }
    }
}
