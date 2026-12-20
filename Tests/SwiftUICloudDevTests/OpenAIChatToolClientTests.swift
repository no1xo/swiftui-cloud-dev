import Foundation
import XCTest
@testable import SwiftUICloudDev

private struct StubCredentialStore: CredentialStoring {
    let value: String
    func save(_ credential: String, reference: String) throws -> String { reference }
    func read(reference: String) throws -> String { value }
    func delete(reference: String) throws {}
}

private actor StubOpenAITransport: OpenAIChatToolTransport {
    let responseData: Data
    let statusCode: Int
    private(set) var capturedRequest: URLRequest?

    init(responseData: Data, statusCode: Int = 200) {
        self.responseData = responseData
        self.statusCode = statusCode
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        capturedRequest = request
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        return (responseData, response)
    }

    func request() -> URLRequest? { capturedRequest }
}

final class OpenAIChatToolClientTests: XCTestCase {
    private func tool() -> ToolDefinition {
        ToolDefinition(
            name: "lookup",
            description: "Look up a record",
            inputSchema: .object(["type": .string("object")]),
            capability: .readOnly
        )
    }

    private func connection(provider: AIProvider = .openAI) -> ProviderConnection {
        ProviderConnection(
            name: "Test",
            provider: provider,
            baseURL: "https://api.example.test/v1",
            credentialReference: "credential-ref"
        )
    }

    func testSendsAuthenticatedChatCompletionsRequestAndDecodesToolCall() async throws {
        let response = Data("""
        {"choices":[{"message":{"tool_calls":[{"id":"call_a","type":"function","function":{"name":"lookup","arguments":"{}"}}]}}]}
        """.utf8)
        let transport = StubOpenAITransport(responseData: response)
        let client = OpenAIChatToolClient(
            credentialStore: StubCredentialStore(value: "secret-test-key"),
            transport: transport
        )

        let calls = try await client.requestToolCalls(
            connection: connection(),
            modelID: "test-model",
            messages: .array([.object(["role": .string("user"), "content": .string("hello")])]),
            tools: [tool()]
        )

        XCTAssertEqual(calls, [ToolCall(callID: "call_a", name: "lookup", arguments: .object([:]))])
        let capturedRequest = await transport.request()
        let request = try XCTUnwrap(capturedRequest)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://api.example.test/v1/chat/completions")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer secret-test-key")
        let body = try XCTUnwrap(request.httpBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["model"] as? String, "test-model")
        XCTAssertEqual(json["tool_choice"] as? String, "auto")
        XCTAssertFalse(String(decoding: body, as: UTF8.self).contains("secret-test-key"))
    }

    func testRejectsNonOpenAIProviderBeforeTransport() async {
        let transport = StubOpenAITransport(responseData: Data())
        let client = OpenAIChatToolClient(
            credentialStore: StubCredentialStore(value: "key"),
            transport: transport
        )
        do {
            _ = try await client.requestToolCalls(
                connection: connection(provider: .gemini),
                modelID: "model",
                messages: .array([]),
                tools: []
            )
            XCTFail("Expected unsupported provider error")
        } catch {
            XCTAssertEqual(error as? OpenAIChatToolClientError, .unsupportedProvider)
        }
        let capturedRequest = await transport.request()
        XCTAssertNil(capturedRequest)
    }

    func testSanitizesHTTPFailureToStatusOnly() async {
        let transport = StubOpenAITransport(responseData: Data("private provider detail".utf8), statusCode: 401)
        let client = OpenAIChatToolClient(
            credentialStore: StubCredentialStore(value: "key"),
            transport: transport
        )
        do {
            _ = try await client.requestToolCalls(
                connection: connection(),
                modelID: "model",
                messages: .array([]),
                tools: []
            )
            XCTFail("Expected HTTP status error")
        } catch {
            XCTAssertEqual(error as? OpenAIChatToolClientError, .httpStatus(401))
            XCTAssertFalse(String(describing: error).contains("private provider detail"))
        }
    }
}
