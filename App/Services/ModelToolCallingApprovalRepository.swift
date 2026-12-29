import Combine
import Foundation

/// Stores explicit tool-calling capability confirmations per provider connection and model ID.
/// Model names are never used to infer tool support.
@MainActor
final class ModelToolCallingApprovalRepository: ObservableObject {
    @Published private(set) var approvals: [UUID: Set<String>] = [:]

    private let defaults: UserDefaults
    private let storageKey: String

    init(
        defaults: UserDefaults = .standard,
        storageKey: String = "modelToolCallingApprovals.v1"
    ) {
        self.defaults = defaults
        self.storageKey = storageKey
        if let data = defaults.object(forKey: storageKey) as? Data,
           let decoded = try? JSONDecoder().decode([UUID: Set<String>].self, from: data) {
            approvals = decoded
        }
    }

    func isApproved(connectionID: UUID, modelID: String) -> Bool {
        approvals[connectionID]?.contains(modelID) == true
    }

    func setApproved(_ approved: Bool, connectionID: UUID, modelID: String) {
        guard !modelID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        var updated = approvals
        if approved {
            updated[connectionID, default: []].insert(modelID)
        } else {
            updated[connectionID]?.remove(modelID)
            if updated[connectionID]?.isEmpty == true {
                updated.removeValue(forKey: connectionID)
            }
        }
        guard let data = try? JSONEncoder().encode(updated) else { return }
        defaults.set(data, forKey: storageKey)
        approvals = updated
    }
}
