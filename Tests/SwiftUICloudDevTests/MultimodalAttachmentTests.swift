import XCTest
@testable import SwiftUICloudDev

final class MultimodalAttachmentTests: XCTestCase {
    func testUnknownCapabilitiesBlockAttachmentRatherThanAssumingSupport() {
        let image = attachment(kind: .image, mimeType: "image/jpeg")

        XCTAssertThrowsError(
            try AttachmentCompatibility.validate([image], for: .unknown)
        ) { error in
            XCTAssertEqual(error as? AttachmentValidationError, .capabilityUnknown(.image))
        }
    }

    func testSupportedImageAndDocumentAreAccepted() throws {
        let attachments = [
            attachment(kind: .image, mimeType: "image/png"),
            attachment(kind: .document, mimeType: "application/pdf")
        ]
        let capabilities = ModelModalityCapabilities(
            images: .supported,
            videos: .unsupported,
            documents: .supported
        )

        XCTAssertNoThrow(try AttachmentCompatibility.validate(attachments, for: capabilities))
    }

    func testUnsupportedVideoIsRejected() {
        let video = attachment(kind: .video, mimeType: "video/mp4")
        let capabilities = ModelModalityCapabilities(
            images: .supported,
            videos: .unsupported,
            documents: .supported
        )

        XCTAssertThrowsError(
            try AttachmentCompatibility.validate([video], for: capabilities)
        ) { error in
            XCTAssertEqual(error as? AttachmentValidationError, .unsupportedByModel(.video))
        }
    }

    func testMimeTypeMustMatchAttachmentKind() {
        let mislabeled = attachment(kind: .image, mimeType: "application/pdf")

        XCTAssertEqual(mislabeled.validationError, .mimeTypeMismatch)
    }

    func testAttachmentFilenameRejectsHeaderInjectionAndOversizedNames() {
        let injected = ChatAttachment(
            fileName: "photo.jpg\\r\\nX-Injected: yes",
            mimeType: "image/jpeg",
            kind: .image,
            data: Data([0x01])
        )
        let oversized = ChatAttachment(
            fileName: String(repeating: "a", count: AttachmentLimits.maximumFileNameBytes + 1),
            mimeType: "image/jpeg",
            kind: .image,
            data: Data([0x01])
        )

        XCTAssertEqual(injected.validationError, .invalidFileName)
        XCTAssertEqual(oversized.validationError, .invalidFileName)
    }

    func testMIMETypeStressSetRejectsUntrustedTypes() {
        let hostileTypes = (0..<1_000).map { "image/x-\\($0);\\r\\nheader=value" }
        for mimeType in hostileTypes {
            let attachment = ChatAttachment(
                fileName: "payload.bin",
                mimeType: mimeType,
                kind: .image,
                data: Data([0x01])
            )
            XCTAssertEqual(attachment.validationError, .mimeTypeMismatch)
        }
    }

    func testEmptyFilesAreRejected() {
        let empty = ChatAttachment(
            fileName: "empty.png",
            mimeType: "image/png",
            kind: .image,
            data: Data()
        )

        XCTAssertEqual(empty.validationError, .emptyFile)
    }

    func testPerFileSizeLimitIsEnforced() {
        let large = ChatAttachment(
            fileName: "large.pdf",
            mimeType: "application/pdf",
            kind: .document,
            data: Data(repeating: 0, count: AttachmentLimits.maximumBytesPerFile + 1)
        )

        XCTAssertEqual(large.validationError, .fileTooLarge)
    }

    func testAggregateMessageSizeLimitIsEnforced() {
        let payload = Data(repeating: 0, count: AttachmentLimits.maximumBytesPerFile)
        let attachments = [
            ChatAttachment(fileName: "one.pdf", mimeType: "application/pdf", kind: .document, data: payload),
            ChatAttachment(fileName: "two.pdf", mimeType: "application/pdf", kind: .document, data: payload)
        ]
        let capabilities = ModelModalityCapabilities(
            images: .supported,
            videos: .supported,
            documents: .supported
        )

        XCTAssertThrowsError(
            try AttachmentCompatibility.validate(attachments, for: capabilities)
        ) { error in
            XCTAssertEqual(error as? AttachmentValidationError, .totalSizeExceeded)
        }
    }

    func testMaximumAttachmentCountIsEnforced() {
        let attachments = (0...AttachmentLimits.maximumAttachmentsPerMessage).map { _ in
            attachment(kind: .image, mimeType: "image/jpeg")
        }
        let capabilities = ModelModalityCapabilities(
            images: .supported,
            videos: .supported,
            documents: .supported
        )

        XCTAssertThrowsError(
            try AttachmentCompatibility.validate(attachments, for: capabilities)
        ) { error in
            XCTAssertEqual(error as? AttachmentValidationError, .tooManyAttachments)
        }
    }

    private func attachment(kind: AttachmentKind, mimeType: String) -> ChatAttachment {
        ChatAttachment(
            fileName: "sample.\(kind.rawValue)",
            mimeType: mimeType,
            kind: kind,
            data: Data([0x01, 0x02, 0x03])
        )
    }
}
