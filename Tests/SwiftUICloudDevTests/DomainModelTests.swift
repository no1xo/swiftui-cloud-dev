import XCTest
@testable import SwiftUICloudDev

final class DomainModelTests: XCTestCase {
    func testModelFormatsExposeGGUFAndMLX() {
        XCTAssertEqual(
            Set(ModelFormat.allCases),
            Set([.gguf, .mlx])
        )
    }

    func testModelDescriptorPreservesFormatAndLocation() {
        let model = ModelDescriptor(
            displayName: "Tiny model",
            format: .gguf,
            localPath: "/models/tiny.gguf",
            sizeInBytes: 1_024
        )

        XCTAssertEqual(model.format, .gguf)
        XCTAssertEqual(model.localPath, "/models/tiny.gguf")
        XCTAssertEqual(model.sizeInBytes, 1_024)
    }

    func testDefaultInferenceConfigurationIsValid() {
        XCTAssertTrue(InferenceConfiguration.defaults.isValid)
    }

    func testInferenceConfigurationRejectsOutputLargerThanContext() {
        let configuration = InferenceConfiguration(
            contextSize: 1024,
            maximumOutputTokens: 2048,
            temperature: 0.7
        )

        XCTAssertFalse(configuration.isValid)
    }

    func testInferenceConfigurationRejectsTemperatureOutsideRange() {
        let configuration = InferenceConfiguration(
            contextSize: 2048,
            maximumOutputTokens: 512,
            temperature: 2.1
        )

        XCTAssertFalse(configuration.isValid)
    }

    func testDefaultServerConfigurationIsValidAndKeepsNetworkAccessDisabled() {
        XCTAssertTrue(ServerConfiguration.defaults.isValid)
        XCTAssertFalse(ServerConfiguration.defaults.allowsLocalNetworkAccess)
    }

    func testServerConfigurationCanExplicitlyOptIntoLocalNetworkAccess() {
        let configuration = ServerConfiguration(
            port: 8080,
            allowsLocalNetworkAccess: true
        )

        XCTAssertTrue(configuration.isValid)
        XCTAssertTrue(configuration.allowsLocalNetworkAccess)
    }

    func testServerConfigurationRejectsZeroPort() {
        XCTAssertFalse(
            ServerConfiguration(port: 0, allowsLocalNetworkAccess: false).isValid
        )
    }
}


private struct FixedConversationTokenCounter: ConversationTokenCounting {
    let tokensPerMessage: Int
    let invalidCount: Int?

    init(tokensPerMessage: Int = 1, invalidCount: Int? = nil) {
        self.tokensPerMessage = tokensPerMessage
        self.invalidCount = invalidCount
    }

    func tokenCount(for messages: [ConversationMessage]) throws -> Int {
        invalidCount ?? (messages.count * tokensPerMessage)
    }
}

final class ConversationContextPlannerTests: XCTestCase {
    func testSelectionKeepsSystemMessagesAndNewestContiguousHistory() throws {
        let messages = [
            ConversationMessage(role: .system, content: "system"),
            ConversationMessage(role: .user, content: "old user"),
            ConversationMessage(role: .assistant, content: "old answer"),
            ConversationMessage(role: .user, content: "latest user")
        ]

        let selection = try ConversationContextPlanner.select(
            from: messages,
            maximumTokens: 3,
            tokenCounter: FixedConversationTokenCounter()
        )

        XCTAssertEqual(selection.messages.map(\\.content), [
            "system", "old answer", "latest user"
        ])
        XCTAssertEqual(selection.omittedMessageIDs, [messages[1].id])
        XCTAssertEqual(selection.tokenCount, 3)
    }

    func testSelectionRejectsBudgetThatCannotFitRequiredMessages() {
        let messages = [
            ConversationMessage(role: .system, content: "system"),
            ConversationMessage(role: .user, content: "latest")
        ]

        XCTAssertThrowsError(
            try ConversationContextPlanner.select(
                from: messages,
                maximumTokens: 1,
                tokenCounter: FixedConversationTokenCounter()
            )
        ) { error in
            XCTAssertEqual(
                error as? ConversationContextError,
                .requiredMessagesExceedBudget
            )
        }
    }

    func testSelectionRejectsNonPositiveBudget() {
        XCTAssertThrowsError(
            try ConversationContextPlanner.select(
                from: [],
                maximumTokens: 0,
                tokenCounter: FixedConversationTokenCounter()
            )
        ) { error in
            XCTAssertEqual(error as? ConversationContextError, .invalidTokenBudget)
        }
    }

    func testSelectionRejectsInvalidTokenizerResult() {
        let message = ConversationMessage(role: .user, content: "hello")

        XCTAssertThrowsError(
            try ConversationContextPlanner.select(
                from: [message],
                maximumTokens: 10,
                tokenCounter: FixedConversationTokenCounter(invalidCount: -1)
            )
        ) { error in
            XCTAssertEqual(error as? ConversationContextError, .invalidTokenCount)
        }
    }

    func testEmptyConversationProducesEmptySelection() throws {
        let selection = try ConversationContextPlanner.select(
            from: [],
            maximumTokens: 10,
            tokenCounter: FixedConversationTokenCounter()
        )

        XCTAssertTrue(selection.messages.isEmpty)
        XCTAssertTrue(selection.omittedMessageIDs.isEmpty)
        XCTAssertEqual(selection.tokenCount, 0)
    }
}
