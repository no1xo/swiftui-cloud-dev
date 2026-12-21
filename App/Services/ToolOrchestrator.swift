import Foundation

enum ToolOrchestratorError: Error, Equatable {
    case resultCallIDMismatch
    case resultTooLarge
    case totalOutputTooLarge
    case timedOut
}

/// Executes a validated batch sequentially. Side-effecting tools require an
/// explicit approval decision supplied by the active UI/request context.
struct ToolOrchestrator: Sendable {
    static let maximumTotalOutputBytes = 128 * 1_024

    private let gate = ToolCallGate()

    func execute(
        _ calls: [ToolCall],
        registeredTools: [ToolDefinition],
        toolUseEnabled: Bool,
        executor: any ToolExecuting,
        timeout: Duration = .seconds(15),
        requestApproval: @Sendable (PreparedToolCall) async -> Bool
    ) async throws -> [ToolResult] {
        precondition(timeout > .zero, "Tool execution timeout must be positive.")
        let preparedCalls = try gate.prepare(
            calls,
            registeredTools: registeredTools,
            toolUseEnabled: toolUseEnabled
        )

        var results: [ToolResult] = []
        results.reserveCapacity(preparedCalls.count)
        var totalOutputBytes = 0

        for prepared in preparedCalls {
            try Task.checkCancellation()

            if prepared.approvalRequirement == .userConfirmation {
                let approved = await requestApproval(prepared)
                try Task.checkCancellation()
                guard approved else {
                    let denied = ToolResult(
                        callID: prepared.call.callID,
                        content: "User approval was not granted; the tool was not executed.",
                        isError: true
                    )
                    totalOutputBytes += denied.content.utf8.count
                    guard totalOutputBytes <= Self.maximumTotalOutputBytes else {
                        throw ToolOrchestratorError.totalOutputTooLarge
                    }
                    results.append(denied)
                    continue
                }
            }

            let result: ToolResult
            do {
                result = try await executeWithTimeout(prepared.call, executor: executor, timeout: timeout)
            } catch let error as ToolOrchestratorError where error == .timedOut {
                throw error
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                result = ToolResult(
                    callID: prepared.call.callID,
                    content: "Tool execution failed.",
                    isError: true
                )
            }

            try Task.checkCancellation()
            guard result.callID == prepared.call.callID else {
                throw ToolOrchestratorError.resultCallIDMismatch
            }
            guard result.isWithinOutputLimit else {
                throw ToolOrchestratorError.resultTooLarge
            }

            totalOutputBytes += result.content.utf8.count
            guard totalOutputBytes <= Self.maximumTotalOutputBytes else {
                throw ToolOrchestratorError.totalOutputTooLarge
            }
            results.append(result)
        }

        return results
    }

    private func executeWithTimeout(
        _ call: ToolCall,
        executor: any ToolExecuting,
        timeout: Duration
    ) async throws -> ToolResult {
        try await withThrowingTaskGroup(of: ToolResult.self) { group in
            defer { group.cancelAll() }
            group.addTask {
                try await executor.execute(call)
            }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw ToolOrchestratorError.timedOut
            }
            guard let result = try await group.next() else {
                throw ToolOrchestratorError.timedOut
            }
            return result
        }
    }
}
