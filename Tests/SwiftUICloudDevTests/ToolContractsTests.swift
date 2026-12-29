import XCTest
#if canImport(SwiftUICloudDev)
@testable import SwiftUICloudDev
#else
@testable import SwiftUICloudDevCore
#endif

final class ToolContractsTests: XCTestCase {
    private let validator = ToolSchemaValidator()

    private func definition(
        schema: ToolJSONValue? = nil,
        name: String = "lookup",
        capability: ToolCapability = .readOnly
    ) -> ToolDefinition {
        ToolDefinition(
            name: name,
            description: "Look up a record",
            inputSchema: schema ?? .object([
                "type": .string("object"),
                "properties": .object([
                    "query": .object(["type": .string("string"), "maxLength": .number(80)]),
                    "limit": .object(["type": .string("integer")])
                ]),
                "required": .array([.string("query")]),
                "additionalProperties": .bool(false)
            ]),
            capability: capability
        )
    }

    func testValidToolCallPassesSchemaValidation() throws {
        let call = ToolCall(
            callID: "call-1",
            name: "lookup",
            arguments: .object(["query": .string("swift concurrency"), "limit": .number(5)])
        )
        XCTAssertNoThrow(try validator.validate(call, against: definition()))
    }

    func testUnknownToolAndNonObjectArgumentsAreRejected() {
        let unknown = ToolCall(callID: "1", name: "other", arguments: .object([:]))
        XCTAssertThrowsError(try validator.validate(unknown, against: definition())) {
            XCTAssertEqual($0 as? ToolValidationError, .unknownTool)
        }
        let nonObject = ToolCall(callID: "2", name: "lookup", arguments: .array([]))
        XCTAssertThrowsError(try validator.validate(nonObject, against: definition())) {
            XCTAssertEqual($0 as? ToolValidationError, .argumentsMustBeObject)
        }
    }

    func testRequiredPropertyTypeAndAdditionalPropertiesAreEnforced() {
        let missing = ToolCall(callID: "1", name: "lookup", arguments: .object([:]))
        XCTAssertThrowsError(try validator.validate(missing, against: definition())) {
            XCTAssertEqual($0 as? ToolValidationError, .missingRequiredProperty("query"))
        }
        let wrongType = ToolCall(callID: "2", name: "lookup", arguments: .object(["query": .number(2)]))
        XCTAssertThrowsError(try validator.validate(wrongType, against: definition())) {
            XCTAssertEqual($0 as? ToolValidationError, .typeMismatch(path: "$.query", expected: "string"))
        }
        let extra = ToolCall(callID: "3", name: "lookup", arguments: .object([
            "query": .string("x"), "admin": .bool(true)
        ]))
        XCTAssertThrowsError(try validator.validate(extra, against: definition())) {
            XCTAssertEqual($0 as? ToolValidationError, .additionalPropertyNotAllowed("admin"))
        }
    }

    func testStringAndArrayConstraintsAreEnforced() {
        let stringCall = ToolCall(callID: "1", name: "lookup", arguments: .object([
            "query": .string(String(repeating: "x", count: 81))
        ]))
        XCTAssertThrowsError(try validator.validate(stringCall, against: definition()))

        let arrayDefinition = definition(schema: .object([
            "type": .string("object"),
            "properties": .object([
                "values": .object([
                    "type": .string("array"), "maxItems": .number(1),
                    "items": .object(["type": .string("integer")])
                ])
            ]),
            "required": .array([.string("values")])
        ]))
        let arrayCall = ToolCall(callID: "2", name: "lookup", arguments: .object([
            "values": .array([.number(1), .number(2)])
        ]))
        XCTAssertThrowsError(try validator.validate(arrayCall, against: arrayDefinition))
    }

    func testArgumentNestingAndByteLimitsAreEnforced() {
        var nested: ToolJSONValue = .string("end")
        for _ in 0..<15 { nested = .array([nested]) }
        let nestedCall = ToolCall(callID: "1", name: "lookup", arguments: .object(["query": nested]))
        XCTAssertThrowsError(try validator.validate(nestedCall, against: definition()))

        let oversized = ToolCall(callID: "2", name: "lookup", arguments: .object([
            "query": .string(String(repeating: "x", count: ToolSchemaValidator.maximumArgumentBytes))
        ]))
        XCTAssertThrowsError(try validator.validate(oversized, against: definition()))
    }

    func testToolDefinitionRejectsUnsafeNamesAndOversizedDescriptions() {
        let invalidName = definition(name: "lookup;delete")
        XCTAssertFalse(invalidName.isValid)
        let oversizedDescription = ToolDefinition(
            name: "valid_name",
            description: String(repeating: "d", count: 1_025),
            inputSchema: .object(["type": .string("object")]),
            capability: .destructive
        )
        XCTAssertFalse(oversizedDescription.isValid)
    }

    func testJSONValueRoundTripsThroughCodable() throws {
        let original: ToolJSONValue = .object([
            "name": .string("search"),
            "count": .number(3),
            "enabled": .bool(false),
            "items": .array([.string("a"), .null])
        ])
        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(ToolJSONValue.self, from: encoded)
        XCTAssertEqual(decoded, original)
    }

    func testToolResultEnforcesOutputByteLimit() {
        let accepted = ToolResult(callID: "1", content: "ok", isError: false)
        let rejected = ToolResult(
            callID: "2",
            content: String(repeating: "x", count: ToolSchemaValidator.maximumResultBytes + 1),
            isError: false
        )
        XCTAssertTrue(accepted.isWithinOutputLimit)
        XCTAssertFalse(rejected.isWithinOutputLimit)
    }
}
