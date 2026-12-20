import Foundation

enum OpenAIChatToolAdapterError: Error, Equatable {
    case invalidToolDefinition
    case tooManyTools
    case requestTooLarge
    case responseTooLarge
    case malformedResponse
    case tooManyToolCalls
    case invalidToolCall
    case invalidArguments
}

/// Translates the app's provider-neutral tool contracts to and from
/// OpenAI Chat Completions' function-tool message format.
/// This type performs serialization only; it does not make network requests.
struct OpenAIChatToolAdapter {
    static let maximumTools = 32
    static let maximumRequestBytes = 256 * 1_024
    static let maximumResponseBytes = 1 * 1_024 * 1_024
    static let maximumToolCalls = 8
    static let maximumCallIDBytes = 128

    func encodeToolDefinitions(_ definitions: [ToolDefinition]) throws -> Data {
        guard definitions.count <= Self.maximumTools else {
            throw OpenAIChatToolAdapterError.tooManyTools
        }
        guard definitions.allSatisfy(\.isValid),
              Set(definitions.map(\.name)).count == definitions.count else {
            throw OpenAIChatToolAdapterError.invalidToolDefinition
        }

        let tools: [ToolJSONValue] = definitions.map { definition in
            .object([
                "type": .string("function"),
                "function": .object([
                    "name": .string(definition.name),
                    "description": .string(definition.description),
                    "parameters": definition.inputSchema
                ])
            ])
        }
        let data = try JSONEncoder().encode(ToolJSONValue.object(["tools": .array(tools)]))
        guard data.count <= Self.maximumRequestBytes else {
            throw OpenAIChatToolAdapterError.requestTooLarge
        }
        return data
    }

    func decodeToolCalls(from data: Data) throws -> [ToolCall] {
        guard data.count <= Self.maximumResponseBytes else {
            throw OpenAIChatToolAdapterError.responseTooLarge
        }
        let response: ChatCompletionResponse
        do {
            response = try JSONDecoder().decode(ChatCompletionResponse.self, from: data)
        } catch {
            throw OpenAIChatToolAdapterError.malformedResponse
        }

        let rawCalls = response.choices.flatMap { $0.message.toolCalls ?? [] }
        guard rawCalls.count <= Self.maximumToolCalls else {
            throw OpenAIChatToolAdapterError.tooManyToolCalls
        }

        return try rawCalls.map { raw in
            guard !raw.id.isEmpty, raw.id.utf8.count <= Self.maximumCallIDBytes,
                  !raw.function.name.isEmpty, raw.function.name.utf8.count <= 64,
                  raw.function.arguments.utf8.count <= ToolSchemaValidator.maximumArgumentBytes else {
                throw OpenAIChatToolAdapterError.invalidToolCall
            }
            let arguments: ToolJSONValue
            do {
                arguments = try JSONDecoder().decode(
                    ToolJSONValue.self,
                    from: Data(raw.function.arguments.utf8)
                )
            } catch {
                throw OpenAIChatToolAdapterError.invalidArguments
            }
            guard case .object = arguments else {
                throw OpenAIChatToolAdapterError.invalidArguments
            }
            return ToolCall(callID: raw.id, name: raw.function.name, arguments: arguments)
        }
    }
}

private struct ChatCompletionResponse: Decodable {
    let choices: [Choice]

    struct Choice: Decodable {
        let message: Message
    }

    struct Message: Decodable {
        let toolCalls: [RawToolCall]?

        enum CodingKeys: String, CodingKey {
            case toolCalls = "tool_calls"
        }
    }

    struct RawToolCall: Decodable {
        let id: String
        let function: Function
    }

    struct Function: Decodable {
        let name: String
        let arguments: String
    }
}
