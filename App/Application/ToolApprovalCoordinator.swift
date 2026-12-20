import Combine
import Foundation

/// Bridges an asynchronous tool-execution approval request to the SwiftUI presentation layer.
/// A missing, stale, or cancelled approval is always treated as a denial.
@MainActor
final class ToolApprovalCoordinator: ObservableObject {
    @Published private(set) var pending: PreparedToolCall?

    private var continuation: CheckedContinuation<Bool, Never>?

    func requestApproval(for prepared: PreparedToolCall) async -> Bool {
        guard prepared.approvalRequirement == .userConfirmation,
              pending == nil,
              continuation == nil else {
            return false
        }

        let callID = prepared.call.callID
        pending = prepared

        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                self.continuation = continuation
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.resolve(callID: callID, approved: false)
            }
        }
    }

    func resolve(callID: String, approved: Bool) {
        guard pending?.call.callID == callID,
              let continuation else {
            return
        }

        self.continuation = nil
        pending = nil
        continuation.resume(returning: approved)
    }

    func denyPendingRequest() {
        guard let callID = pending?.call.callID else { return }
        resolve(callID: callID, approved: false)
    }
}
