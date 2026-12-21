import XCTest
@testable import SwiftUICloudDev

final class DomainModelTests: XCTestCase {
    func testOnlyUserMessagesCanOwnAttachments() {
        let attachment = ChatAttachment(
            fileName: "assistant.png",
            mimeType: "image/png",
            kind: .image,
            data: Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        )
        let message = ConversationMessage(
            role: .assistant,
            content: "This should not own an attachment.",
            attachments: [attachment]
        )

        XCTAssertNotNil(message.validationError)
    }

    func testLegacyConversationMessageDecodesWithoutAttachmentField() throws {
        let data = Data(#"{"id":"00000000-0000-4000-8000-000000000001","role":"user","content":"Legacy message","createdAt":0}"#.utf8)
        let message = try JSONDecoder().decode(ConversationMessage.self, from: data)

        XCTAssertEqual(message.content, "Legacy message")
        XCTAssertTrue(message.attachments.isEmpty)
    }

    func testConversationSummaryCanBeBuiltFromRepositoryMetadata() {
        let id = UUID()
        let updatedAt = Date(timeIntervalSince1970: 1_700_000_000)
        let summary = ConversationSummary(
            id: id,
            title: "Metadata-only summary",
            updatedAt: updatedAt,
            messageCount: 42
        )

        XCTAssertEqual(summary.id, id)
        XCTAssertEqual(summary.title, "Metadata-only summary")
        XCTAssertEqual(summary.updatedAt, updatedAt)
        XCTAssertEqual(summary.messageCount, 42)
    }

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

    func testInferenceConfigurationRejectsTemperatureOutsideRange() {
        XCTAssertFalse(InferenceConfiguration(temperature: 2.1).isValid)
    }

    func testLegacyTokenLimitFieldsAreIgnoredWhenDecodingConfiguration() throws {
        let data = Data(#"{"contextSize":4096,"maximumOutputTokens":512,"temperature":0.4}"#.utf8)
        let configuration = try JSONDecoder().decode(InferenceConfiguration.self, from: data)

        XCTAssertEqual(configuration, InferenceConfiguration(temperature: 0.4))
        let encoded = try JSONEncoder().encode(configuration)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        XCTAssertNil(object["contextSize"])
        XCTAssertNil(object["maximumOutputTokens"])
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

