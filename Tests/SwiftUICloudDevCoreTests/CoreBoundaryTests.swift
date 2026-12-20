import XCTest
@testable import SwiftUICloudDevCore

final class CoreBoundaryTests: XCTestCase {
    func testConversationRejectsDuplicateMessageIdentifiers() {
        let messageID = UUID()
        let first = ConversationMessage(
            id: messageID,
            role: .user,
            content: "first"
        )
        let second = ConversationMessage(
            id: messageID,
            role: .assistant,
            content: "second"
        )
        let conversation = Conversation(messages: [first, second])

        XCTAssertEqual(
            conversation.validationError,
            "Conversation message identifiers must be unique."
        )
    }

    func testInferenceConfigurationRejectsOutputLargerThanContext() {
        let configuration = InferenceConfiguration(
            contextSize: 1_024,
            maximumOutputTokens: 2_048,
            temperature: 0.7
        )

        XCTAssertEqual(
            configuration.validationError,
            "Maximum output tokens cannot exceed context size."
        )
    }

    func testResourceAssessmentBlocksInferenceWhenPeakMemoryExceedsAvailableMemory() {
        let profile = ModelRuntimeProfile(
            weightsBytes: 800,
            keyValueCacheBytes: 200,
            computeBufferBytes: 100,
            runtimeOverheadBytes: 100
        )

        let assessment = ModelResourceAssessment.evaluateInference(
            runtimeProfile: profile,
            availableAppMemoryBytes: 1_000
        )

        XCTAssertEqual(assessment.status, .insufficientMemory)
        XCTAssertFalse(assessment.canAttemptInference)
    }

    func testFileConversationRepositoryPersistsConversationAcrossInstances() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        defer {
            try? FileManager.default.removeItem(at: directory)
        }

        let fileURL = directory.appendingPathComponent("conversations.json")
        let conversationID = UUID()
        let timestamp = Date(timeIntervalSince1970: 1_700_000_000)
        var conversation = Conversation(
            id: conversationID,
            title: "Portable persistence",
            createdAt: timestamp
        )
        conversation.append(
            ConversationMessage(
                role: .user,
                content: "Persist this record",
                createdAt: timestamp.addingTimeInterval(1)
            )
        )

        try await FileConversationRepository(fileURL: fileURL).save(conversation)

        let restored = try await FileConversationRepository(fileURL: fileURL)
            .conversation(id: conversationID)

        XCTAssertEqual(restored, conversation)
    }
}
