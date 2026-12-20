import XCTest
@testable import SwiftUICloudDev

@MainActor
final class ToolApprovalCoordinatorTests: XCTestCase {
    private func preparedCall() -> PreparedToolCall {
        PreparedToolCall(
            call: ToolCall(
                callID: "call-approval-1",
                name: "send_message",
                arguments: .object(["text": .string("hello")])
            ),
            capability: .externalSideEffect,
            approvalRequirement: .userConfirmation
        )
    }

    func testApprovalResumesWaitingRequestAndClearsPendingState() async {
        let coordinator = ToolApprovalCoordinator()
        let prepared = preparedCall()
        let request = Task {
            await coordinator.requestApproval(for: prepared)
        }

        await Task.yield()
        XCTAssertEqual(coordinator.pending, prepared)

        coordinator.resolve(callID: prepared.call.callID, approved: true)
        let approved = await request.value

        XCTAssertTrue(approved)
        XCTAssertNil(coordinator.pending)
    }

    func testStaleCallIDCannotApprovePendingRequest() async {
        let coordinator = ToolApprovalCoordinator()
        let prepared = preparedCall()
        let request = Task {
            await coordinator.requestApproval(for: prepared)
        }

        await Task.yield()
        coordinator.resolve(callID: "different-call", approved: true)
        XCTAssertEqual(coordinator.pending, prepared)

        coordinator.resolve(callID: prepared.call.callID, approved: false)
        let approved = await request.value

        XCTAssertFalse(approved)
        XCTAssertNil(coordinator.pending)
    }

    func testCancellationAutomaticallyDeniesPendingRequest() async {
        let coordinator = ToolApprovalCoordinator()
        let request = Task {
            await coordinator.requestApproval(for: preparedCall())
        }

        await Task.yield()
        request.cancel()
        let approved = await request.value

        XCTAssertFalse(approved)
        XCTAssertNil(coordinator.pending)
    }

    func testReadOnlyCallCannotEnterApprovalPrompt() async {
        let coordinator = ToolApprovalCoordinator()
        let readOnly = PreparedToolCall(
            call: preparedCall().call,
            capability: .readOnly,
            approvalRequirement: .none
        )

        let approved = await coordinator.requestApproval(for: readOnly)

        XCTAssertFalse(approved)
        XCTAssertNil(coordinator.pending)
    }
}
