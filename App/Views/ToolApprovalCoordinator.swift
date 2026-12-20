import Combine
import Foundation

/// Bridges asynchronous tool approval to SwiftUI. Missing, stale, or cancelled
/// approvals are denied; only one request may be pending at a time.
@MainActor
final class ToolApprovalCoordinator: ObservableObject, ToolApprovalRequesting {
    @Published private(set) var pending: PreparedToolCall?

    private var continuation: CheckedContinuation<Bool, Never>?

    func requestApproval(for prepared: PreparedToolCall) async -> Bool {
        guard !Task.isCancelled,
              prepared.approvalRequirement == .userConfirmation,
              pending == nil,
              continuation == nil else {
            return false
        }

        let callID = prepared.call.callID
        pending = prepared

        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                // Cancellation may have happened after publishing pending but
                // before this continuation was installed.
                guard !Task.isCancelled else {
                    pending = nil
                    continuation.resume(returning: false)
                    return
                }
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
