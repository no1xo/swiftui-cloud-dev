import XCTest
#if canImport(SwiftUICloudDev)
@testable import SwiftUICloudDev
#else
@testable import SwiftUICloudDevCore
#endif

final class OpenAIChatToolAdapterTests: XCTestCase {
    private let adapter = OpenAIChatToolAdapter()

    private func definition(name: String = "search") -> ToolDefinition {
        ToolDefinition(
            name: name,
            description: "Search indexed documents",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "query": .object(["type": .string("string")])
                ]),
                "required": .array([.string("query")]),
                "additionalProperties": .bool(false)
            ]),
            capability: .readOnly
        )
    }

    func testEncodesOpenAIFunctionToolEnvelope() throws {
        let data = try adapter.encodeToolDefinitions([definition()])
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let tools = try XCTUnwrap(root["tools"] as? [[String: Any]])
        XCTAssertEqual(tools.count, 1)
        XCTAssertEqual(tools[0]["type"] as? String, "function")
        let function = try XCTUnwrap(tools[0]["function"] as? [String: Any])
        XCTAssertEqual(function["name"] as? String, "search")
        XCTAssertEqual(function["description"] as? String, "Search indexed documents")
        let parameters = try XCTUnwrap(function["parameters"] as? [String: Any])
        XCTAssertEqual(parameters["type"] as? String, "object")
    }

    func testDecodesToolCallsAndPreservesCallIdentity() throws {
        let data = Data("""
        {
          "choices": [{
            "message": {
              "tool_calls": [{
                "id": "call_123",
                "type": "function",
                "function": {
                  "name": "search",
                  "arguments": "{\\"query\\":\\"swift concurrency\\"}"
                }
              }]
            }
          }]
        }
        """.utf8)

        let calls = try adapter.decodeToolCalls(from: data)
        XCTAssertEqual(calls, [
            ToolCall(
                callID: "call_123",
                name: "search",
                arguments: .object(["query": .string("swift concurrency")])
            )
        ])
    }

    func testMissingToolCallsProducesEmptyList() throws {
        let data = Data(#"{"choices":[{"message":{"content":"No tool needed."}}]}"#.utf8)
        XCTAssertTrue(try adapter.decodeToolCalls(from: data).isEmpty)
    }

    func testRejectsMalformedOrNonObjectArguments() {
        let malformed = Data(#"{"choices":[{"message":{"tool_calls":[{"id":"1","function":{"name":"search","arguments":"{"}}]}}]}"#.utf8)
        XCTAssertThrowsError(try adapter.decodeToolCalls(from: malformed)) {
            XCTAssertEqual($0 as? OpenAIChatToolAdapterError, .invalidArguments)
        }

        let scalar = Data(#"{"choices":[{"message":{"tool_calls":[{"id":"1","function":{"name":"search","arguments":"42"}}]}}]}"#.utf8)
        XCTAssertThrowsError(try adapter.decodeToolCalls(from: scalar)) {
            XCTAssertEqual($0 as? OpenAIChatToolAdapterError, .invalidArguments)
        }
    }

    func testRejectsDuplicateNamesAndExcessiveDefinitions() {
        XCTAssertThrowsError(try adapter.encodeToolDefinitions([definition(), definition()])) {
            XCTAssertEqual($0 as? OpenAIChatToolAdapterError, .invalidToolDefinition)
        }
        let many = (0...OpenAIChatToolAdapter.maximumTools).map { definition(name: "tool_\($0)") }
        XCTAssertThrowsError(try adapter.encodeToolDefinitions(many)) {
            XCTAssertEqual($0 as? OpenAIChatToolAdapterError, .tooManyTools)
        }
    }

    func testRejectsExcessiveToolCalls() {
        let calls = (0...OpenAIChatToolAdapter.maximumToolCalls).map { index in
            """
            {"id":"call_\(index)","type":"function","function":{"name":"search","arguments":"{\\"query\\":\\"x\\"}"}}
            """
        }.joined(separator: ",")
        let data = Data("""
        {"choices":[{"message":{"tool_calls":[\(calls)]}}]}
        """.utf8)
        XCTAssertThrowsError(try adapter.decodeToolCalls(from: data)) {
            XCTAssertEqual($0 as? OpenAIChatToolAdapterError, .tooManyToolCalls)
        }
    }

    func testRejectsOversizedResponse() {
        let data = Data(repeating: 0x20, count: OpenAIChatToolAdapter.maximumResponseBytes + 1)
        XCTAssertThrowsError(try adapter.decodeToolCalls(from: data)) {
            XCTAssertEqual($0 as? OpenAIChatToolAdapterError, .responseTooLarge)
        }
    }
}
