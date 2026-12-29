import XCTest
#if canImport(SwiftUICloudDev)
@testable import SwiftUICloudDev
#else
@testable import SwiftUICloudDevCore
#endif

final class ToolCallGateTests: XCTestCase {
    private let gate = ToolCallGate()

    private func definition(
        name: String = "lookup",
        capability: ToolCapability = .readOnly
    ) -> ToolDefinition {
        ToolDefinition(
            name: name,
            description: "A test tool",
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

    private func call(id: String = "call-1", name: String = "lookup", query: String = "swift") -> ToolCall {
        ToolCall(callID: id, name: name, arguments: .object(["query": .string(query)]))
    }

    func testReadOnlyCallIsPreparedWithoutConfirmation() throws {
        let prepared = try gate.prepare(
            [call()],
            registeredTools: [definition()],
            toolUseEnabled: true
        )
        XCTAssertEqual(prepared.count, 1)
        XCTAssertEqual(prepared[0].capability, .readOnly)
        XCTAssertEqual(prepared[0].approvalRequirement, .none)
    }

    func testExternalAndDestructiveCallsRequireUserConfirmation() throws {
        for capability in [ToolCapability.externalSideEffect, .destructive] {
            let prepared = try gate.prepare(
                [call()],
                registeredTools: [definition(capability: capability)],
                toolUseEnabled: true
            )
            XCTAssertEqual(prepared.first?.approvalRequirement, .userConfirmation)
        }
    }

    func testDisabledToolUseRejectsProposedCalls() {
        XCTAssertThrowsError(try gate.prepare(
            [call()],
            registeredTools: [definition()],
            toolUseEnabled: false
        )) {
            XCTAssertEqual($0 as? ToolCallGateError, .toolUseNotEnabled)
        }
    }

    func testRejectsUnknownToolsInvalidArgumentsAndDuplicateDefinitions() {
        XCTAssertThrowsError(try gate.prepare(
            [call(name: "unknown")],
            registeredTools: [definition()],
            toolUseEnabled: true
        )) {
            XCTAssertEqual($0 as? ToolValidationError, .unknownTool)
        }

        let invalid = ToolCall(callID: "call-2", name: "lookup", arguments: .object([:]))
        XCTAssertThrowsError(try gate.prepare(
            [invalid],
            registeredTools: [definition()],
            toolUseEnabled: true
        )) {
            XCTAssertEqual($0 as? ToolValidationError, .missingRequiredProperty("query"))
        }

        XCTAssertThrowsError(try gate.prepare(
            [],
            registeredTools: [definition(), definition()],
            toolUseEnabled: true
        )) {
            XCTAssertEqual($0 as? ToolValidationError, .invalidDefinition)
        }
    }

    func testRejectsDuplicateIDsOversizedIDsAndExcessiveCalls() {
        XCTAssertThrowsError(try gate.prepare(
            [call(id: "same"), call(id: "same", query: "other")],
            registeredTools: [definition()],
            toolUseEnabled: true
        )) {
            XCTAssertEqual($0 as? ToolCallGateError, .duplicateCallID)
        }

        XCTAssertThrowsError(try gate.prepare(
            [call(id: String(repeating: "x", count: ToolCallGate.maximumCallIDBytes + 1))],
            registeredTools: [definition()],
            toolUseEnabled: true
        )) {
            XCTAssertEqual($0 as? ToolCallGateError, .invalidCallID)
        }

        let many = (0..<ToolCallGate.maximumCallsPerResponse + 1).map {
            call(id: "call-\($0)", query: "query-\($0)")
        }
        XCTAssertThrowsError(try gate.prepare(
            many,
            registeredTools: [definition()],
            toolUseEnabled: true
        )) {
            XCTAssertEqual($0 as? ToolCallGateError, .tooManyCalls)
        }
    }

    func testRejectsRepeatedCallInSameBatchAndAcrossRounds() throws {
        XCTAssertThrowsError(try gate.prepare(
            [call(id: "first"), call(id: "second")],
            registeredTools: [definition()],
            toolUseEnabled: true
        )) {
            XCTAssertEqual($0 as? ToolCallGateError, .repeatedCall)
        }

        let prior = try gate.prepare(
            [call()],
            registeredTools: [definition()],
            toolUseEnabled: true
        )
        // Fingerprints are intentionally opaque; use a repeated prepared call as prior history
        // through the same deterministic representation exposed by the call's JSON encoding.
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let args = try encoder.encode(prior[0].call.arguments)
        let fingerprint = prior[0].call.name + ":" + args.base64EncodedString()
        XCTAssertThrowsError(try gate.prepare(
            [call(id: "next-round")],
            registeredTools: [definition()],
            toolUseEnabled: true,
            previouslySeenFingerprints: [fingerprint]
        )) {
            XCTAssertEqual($0 as? ToolCallGateError, .repeatedCall)
        }
    }

    func testEmptyCallsAllowedWhenToolUseDisabled() throws {
        XCTAssertTrue(try gate.prepare(
            [],
            registeredTools: [],
            toolUseEnabled: false
        ).isEmpty)
    }
}
