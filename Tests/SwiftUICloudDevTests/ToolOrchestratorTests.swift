import XCTest
#if canImport(SwiftUICloudDev)
@testable import SwiftUICloudDev
#else
@testable import SwiftUICloudDevCore
#endif

private actor RecordingToolExecutor: ToolExecuting {
    private(set) var calls: [ToolCall] = []
    var returnedCallID: String?
    var returnedContent: String?

    init(returnedCallID: String? = nil, returnedContent: String? = nil) {
        self.returnedCallID = returnedCallID
        self.returnedContent = returnedContent
    }

    func execute(_ call: ToolCall) async throws -> ToolResult {
        calls.append(call)
        return ToolResult(
            callID: returnedCallID ?? call.callID,
            content: returnedContent ?? "result-\(call.callID)",
            isError: false
        )
    }

    func recordedCalls() -> [ToolCall] { calls }
}

private final class CancellationAwareBlockingToolExecutor: ToolExecuting, @unchecked Sendable {
    let started = XCTestExpectation(description: "Tool execution started")
    let terminated = XCTestExpectation(description: "Tool execution cancelled")

    func execute(_ call: ToolCall) async throws -> ToolResult {
        started.fulfill()
        defer { terminated.fulfill() }
        try await Task.sleep(for: .seconds(30))
        return ToolResult(callID: call.callID, content: "unexpected", isError: false)
    }
}

final class ToolOrchestratorTests: XCTestCase {
    private let orchestrator = ToolOrchestrator()

    private func definition(
        name: String = "lookup",
        capability: ToolCapability = .readOnly
    ) -> ToolDefinition {
        ToolDefinition(
            name: name,
            description: "Test tool",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "query": .object(["type": .string("string"), "maxLength": .number(32)])
                ]),
                "required": .array([.string("query")]),
                "additionalProperties": .bool(false)
            ]),
            capability: capability
        )
    }

    private func call(_ id: String, name: String = "lookup") -> ToolCall {
        ToolCall(callID: id, name: name, arguments: .object(["query": .string(id)]))
    }

    func testExecutesReadOnlyCallsSequentiallyAndPreservesOrder() async throws {
        let executor = RecordingToolExecutor()
        let calls = [call("one"), call("two"), call("three")]
        let results = try await orchestrator.execute(
            calls,
            registeredTools: [definition()],
            toolUseEnabled: true,
            executor: executor,
            requestApproval: { _ in XCTFail("Read-only tool must not request approval"); return false }
        )

        let recordedCalls = await executor.recordedCalls()
        XCTAssertEqual(recordedCalls, calls)
        XCTAssertEqual(results.map(\.callID), ["one", "two", "three"])
        XCTAssertEqual(results.map(\.content), ["result-one", "result-two", "result-three"])
    }

    func testSideEffectIsNotExecutedWithoutApproval() async throws {
        let executor = RecordingToolExecutor()
        let results = try await orchestrator.execute(
            [call("external")],
            registeredTools: [definition(capability: .externalSideEffect)],
            toolUseEnabled: true,
            executor: executor,
            requestApproval: { _ in false }
        )

        let recordedCalls = await executor.recordedCalls()
        XCTAssertTrue(recordedCalls.isEmpty)
        XCTAssertEqual(results.count, 1)
        XCTAssertTrue(results[0].isError)
        XCTAssertTrue(results[0].content.contains("not executed"))
    }

    func testSideEffectExecutesOnlyAfterApproval() async throws {
        let executor = RecordingToolExecutor()
        let results = try await orchestrator.execute(
            [call("approved")],
            registeredTools: [definition(capability: .destructive)],
            toolUseEnabled: true,
            executor: executor,
            requestApproval: { prepared in
                prepared.approvalRequirement == .userConfirmation
            }
        )

        let recordedCalls = await executor.recordedCalls()
        XCTAssertEqual(recordedCalls.map(\.callID), ["approved"])
        XCTAssertFalse(results[0].isError)
    }

    func testRejectsMismatchedResultCallID() async {
        let executor = RecordingToolExecutor(returnedCallID: "wrong-id")
        do {
            _ = try await orchestrator.execute(
                [call("expected")],
                registeredTools: [definition()],
                toolUseEnabled: true,
                executor: executor,
                requestApproval: { _ in false }
            )
            XCTFail("Expected result identity mismatch")
        } catch {
            XCTAssertEqual(error as? ToolOrchestratorError, .resultCallIDMismatch)
        }
    }

    func testRejectsOversizedIndividualAndAggregateResults() async {
        let largeSingle = RecordingToolExecutor(
            returnedContent: String(repeating: "x", count: ToolSchemaValidator.maximumResultBytes + 1)
        )
        do {
            _ = try await orchestrator.execute(
                [call("single")],
                registeredTools: [definition()],
                toolUseEnabled: true,
                executor: largeSingle,
                requestApproval: { _ in false }
            )
            XCTFail("Expected individual output limit")
        } catch {
            XCTAssertEqual(error as? ToolOrchestratorError, .resultTooLarge)
        }

        let aggregate = RecordingToolExecutor(
            returnedContent: String(repeating: "y", count: 20 * 1_024)
        )
        let calls = (0..<7).map { call("aggregate-\($0)") }
        do {
            _ = try await orchestrator.execute(
                calls,
                registeredTools: [definition()],
                toolUseEnabled: true,
                executor: aggregate,
                requestApproval: { _ in false }
            )
            XCTFail("Expected aggregate output limit")
        } catch {
            XCTAssertEqual(error as? ToolOrchestratorError, .totalOutputTooLarge)
        }
    }

    func testToolTimeoutCancelsExecutorAndReturnsTimedOut() async {
        let executor = CancellationAwareBlockingToolExecutor()
        do {
            _ = try await orchestrator.execute(
                [call("timeout")],
                registeredTools: [definition()],
                toolUseEnabled: true,
                executor: executor,
                timeout: .milliseconds(20),
                requestApproval: { _ in false }
            )
            XCTFail("Expected a per-tool timeout.")
        } catch {
            XCTAssertEqual(error as? ToolOrchestratorError, .timedOut)
        }

        await fulfillment(of: [executor.started, executor.terminated], timeout: 2)
    }

    func testCancellationDuringExecutionTerminatesToolExecutor() async {
        let executor = CancellationAwareBlockingToolExecutor()
        let task = Task {
            try await orchestrator.execute(
                [call("cancel-during-execution")],
                registeredTools: [definition()],
                toolUseEnabled: true,
                executor: executor,
                requestApproval: { _ in false }
            )
        }

        await fulfillment(of: [executor.started], timeout: 2)
        task.cancel()

        do {
            _ = try await task.value
            XCTFail("Expected cancellation while the tool was executing.")
        } catch is CancellationError {
            // Expected.
        } catch {
            XCTFail("Unexpected error: \\(error)")
        }

        await fulfillment(of: [executor.terminated], timeout: 2)
    }

    func testCancellationBeforeExecutionPreventsToolInvocation() async {
        let executor = RecordingToolExecutor()
        let approvalStarted = expectation(description: "Side-effect approval requested")
        let task = Task {
            try await orchestrator.execute(
                [call("cancelled")],
                registeredTools: [definition(capability: .externalSideEffect)],
                toolUseEnabled: true,
                executor: executor,
                requestApproval: { _ in
                    approvalStarted.fulfill()
                    do {
                        try await Task.sleep(for: .seconds(30))
                        return true
                    } catch {
                        return false
                    }
                }
            )
        }

        await fulfillment(of: [approvalStarted], timeout: 2)
        task.cancel()

        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {
            // Expected.
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
        let recordedCalls = await executor.recordedCalls()
        XCTAssertTrue(recordedCalls.isEmpty)
    }
}
