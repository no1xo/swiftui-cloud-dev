import Foundation

/// Coalesces provider text deltas and publishes them at a bounded cadence so
/// SwiftUI does not rebuild the message row for every transport chunk.
@MainActor
final class AssistantStreamPump {
    static let flushInterval: Duration = .milliseconds(50)

    private let onFlush: (String) -> Void
    private var pendingText = ""
    private var flushTask: Task<Void, Never>?

    init(onFlush: @escaping (String) -> Void) {
        self.onFlush = onFlush
    }

    func start() {
        guard flushTask == nil else { return }
        flushTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: Self.flushInterval)
                } catch {
                    return
                }
                guard !Task.isCancelled else { return }
                self?.flushPending()
            }
        }
    }

    func append(_ delta: String) {
        guard !delta.isEmpty else { return }
        pendingText.append(contentsOf: delta)
    }

    /// Stops the periodic task and synchronously publishes any trailing text.
    /// Safe to call more than once, including from both completion and defer.
    func finish() {
        flushTask?.cancel()
        flushTask = nil
        flushPending()
    }

    private func flushPending() {
        guard !pendingText.isEmpty else { return }
        let text = pendingText
        pendingText.removeAll(keepingCapacity: true)
        onFlush(text)
    }
}
