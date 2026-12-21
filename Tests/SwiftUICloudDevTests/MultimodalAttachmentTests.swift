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
            fileName: "photo.jpg\r\nX-Injected: yes",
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

    func testDecodedAttachmentFilenameIsNormalizedAtDomainBoundary() throws {
        struct RawAttachment: Encodable {
            let id: UUID
            let fileName: String
            let mimeType: String
            let kind: AttachmentKind
            let data: Data
        }
        let raw = RawAttachment(
            id: UUID(),
            fileName: "  cafe\u{301}.png  ",
            mimeType: "image/png",
            kind: .image,
            data: Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        )
        let encoded = try JSONEncoder().encode(raw)
        let decoded = try JSONDecoder().decode(ChatAttachment.self, from: encoded)

        XCTAssertEqual(decoded.fileName, "café.png")
        XCTAssertNil(decoded.validationError)
    }

    func testFilenameIsNormalizedToNFCAndTrimmed() {
        let attachment = ChatAttachment(
            fileName: "  cafe\u{301}.pdf \n",
            mimeType: "application/pdf",
            kind: .document,
            data: Data("%PDF-1.7".utf8)
        )

        XCTAssertEqual(attachment.fileName, "café.pdf")
        XCTAssertNil(attachment.validationError)
    }

    func testInvalidFilenameErrorExplainsPathAndBidirectionalControlRestrictions() {
        let attachment = ChatAttachment(
            fileName: "photo\\u{202E}fdp.exe",
            mimeType: "application/pdf",
            kind: .document,
            data: Data("%PDF-1.7".utf8)
        )

        XCTAssertEqual(
            attachment.validationError?.errorDescription,
            "Dosya adı yol bileşeni, kontrol veya çift yönlü metin kontrol karakteri içeremez ve 255 UTF-8 baytını aşamaz."
        )
    }

    func testFilenameRejectsPathSeparatorsAndDotDirectoryNames() {
        for fileName in ["../payload.pdf", "folder\\payload.pdf", ".", ".."] {
            let attachment = ChatAttachment(
                fileName: fileName,
                mimeType: "application/pdf",
                kind: .document,
                data: Data([0x01])
            )
            XCTAssertEqual(attachment.validationError, .invalidFileName, "Expected rejection for: \(fileName)")
        }
    }

    func testFilenameRejectsBidirectionalOverrideAndIsolationControls() {
        for fileName in ["photo\u{202E}fdp.exe", "report\u{2066}.pdf"] {
            let attachment = ChatAttachment(
                fileName: fileName,
                mimeType: "application/pdf",
                kind: .document,
                data: Data([0x01])
            )
            XCTAssertEqual(attachment.validationError, .invalidFileName, "Expected rejection for bidi control in: \(fileName)")
        }
    }

    func testMIMETypeStressSetRejectsUntrustedTypes() {
        let hostileTypes = (0..<1_000).map { "image/x-\($0);\r\nheader=value" }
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

    func testGIFValidationAcceptsSingleFrameAndRejectsAnimation() throws {
        let staticGIF = Data(base64Encoded: "R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7")!
        let staticAttachment = ChatAttachment(
            fileName: "still.gif",
            mimeType: "image/gif",
            kind: .image,
            data: staticGIF
        )
        XCTAssertNil(staticAttachment.validationError)

        let bytes = [UInt8](staticGIF)
        let imageStart = try XCTUnwrap(bytes.firstIndex(of: 0x2C))
        let trailer = try XCTUnwrap(bytes.lastIndex(of: 0x3B))
        let imageFrame = Array(bytes[imageStart..<trailer])
        let animatedGIF = Data(Array(bytes[..<trailer]) + imageFrame + [0x3B])
        let animatedAttachment = ChatAttachment(
            fileName: "animated.gif",
            mimeType: "image/gif",
            kind: .image,
            data: animatedGIF
        )
        XCTAssertEqual(animatedAttachment.validationError, .contentTypeMismatch)
    }

    func testGIFValidationRejectsTruncatedMalformedAndTrailingData() throws {
        let validGIF = Data(base64Encoded: "R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7")!
        let validBytes = [UInt8](validGIF)

        let truncatedHeader = Data(validBytes.prefix(12))
        var truncatedColorTableBytes = Array(validBytes.prefix(13))
        truncatedColorTableBytes[10] |= 0x80
        let truncatedColorTable = Data(truncatedColorTableBytes)
        let truncatedImageData = Data(validBytes.dropLast(3))
        let trailingPayload = Data(validBytes + [0x00, 0x01])
        let unknownBlock = Data(validBytes.dropLast() + [0x00, 0x3B])

        for (name, payload) in [
            ("truncated header", truncatedHeader),
            ("truncated global color table", truncatedColorTable),
            ("truncated image data", truncatedImageData),
            ("trailing payload", trailingPayload),
            ("unknown block marker", unknownBlock)
        ] {
            let candidate = ChatAttachment(
                fileName: "\(name).gif",
                mimeType: "image/gif",
                kind: .image,
                data: payload
            )
            XCTAssertEqual(
                candidate.validationError,
                .contentTypeMismatch,
                "Expected malformed GIF rejection for: \(name)"
            )
        }
    }

    func testMIMETypeMustMatchActualFileSignature() {
        let mislabeledPNG = ChatAttachment(
            fileName: "photo.png",
            mimeType: "image/png",
            kind: .image,
            data: Data("not an image".utf8)
        )
        XCTAssertEqual(mislabeledPNG.validationError, .contentTypeMismatch)
    }

    func testDuplicateAttachmentPayloadsAreRejected() {
        let payload = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        let attachments = [
            ChatAttachment(fileName: "first.png", mimeType: "image/png", kind: .image, data: payload),
            ChatAttachment(fileName: "renamed-copy.png", mimeType: "image/png", kind: .image, data: payload)
        ]

        XCTAssertThrowsError(
            try AttachmentCompatibility.validatePayloads(attachments)
        ) { error in
            XCTAssertEqual(error as? AttachmentValidationError, .duplicateAttachment)
        }
    }

    func testDuplicateAttachmentIdentifiersAreRejected() {
        let identifier = UUID()
        let attachments = [
            ChatAttachment(id: identifier, fileName: "first.png", mimeType: "image/png", kind: .image,
                           data: Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])),
            ChatAttachment(id: identifier, fileName: "second.png", mimeType: "image/png", kind: .image,
                           data: Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00]))
        ]

        XCTAssertThrowsError(try AttachmentCompatibility.validatePayloads(attachments)) { error in
            XCTAssertEqual(error as? AttachmentValidationError, .duplicateAttachment)
        }
    }

    func testFailedBatchValidationLeavesExistingDraftUnchanged() {
        let existing = [attachment(kind: .image, mimeType: "image/jpeg")]
        let invalid = ChatAttachment(
            fileName: "empty.pdf",
            mimeType: "application/pdf",
            kind: .document,
            data: Data()
        )

        XCTAssertThrowsError(
            try AttachmentCompatibility.validatedDraft(existing: existing, adding: [invalid])
        )
        XCTAssertEqual(existing.count, 1)
        XCTAssertEqual(existing.first?.fileName, "sample.image")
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

    func testBoundedFileReaderAcceptsExactLimitAndRejectsOneByteOver() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("bounded-reader-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let exactURL = directory.appendingPathComponent("exact.bin")
        let exactBytes = Data(repeating: 0xA5, count: 64 * 1024)
        try exactBytes.write(to: exactURL)
        XCTAssertEqual(
            try BoundedFileReader.read(from: exactURL, maximumBytes: exactBytes.count),
            exactBytes
        )

        let oversizedURL = directory.appendingPathComponent("oversized.bin")
        var oversizedBytes = exactBytes
        oversizedBytes.append(0xFF)
        try oversizedBytes.write(to: oversizedURL)
        XCTAssertThrowsError(
            try BoundedFileReader.read(from: oversizedURL, maximumBytes: exactBytes.count)
        ) { error in
            XCTAssertEqual(error as? BoundedFileReadError, .exceededLimit)
        }
    }

    func testSecurityScopedAccessDenialNeverRunsOperationOrStopsAccess() {
        let url = URL(fileURLWithPath: "/tmp/denied.txt")
        var operationCalled = false
        var stopCalls = 0

        XCTAssertThrowsError(
            try SecurityScopedFileAccess.withAccess(
                to: url,
                startAccessing: { _ in false },
                stopAccessing: { _ in stopCalls += 1 },
                operation: { operationCalled = true }
            )
        ) { error in
            XCTAssertEqual(error as? AttachmentValidationError, .inaccessibleFile)
        }

        XCTAssertFalse(operationCalled)
        XCTAssertEqual(stopCalls, 0)
    }

    func testSecurityScopedAccessStopsExactlyOnceAfterSuccessfulOperation() throws {
        let url = URL(fileURLWithPath: "/tmp/allowed.txt")
        var startCalls = 0
        var stopCalls = 0

        let result = try SecurityScopedFileAccess.withAccess(
            to: url,
            startAccessing: { _ in startCalls += 1; return true },
            stopAccessing: { _ in stopCalls += 1 },
            operation: { "read" }
        )

        XCTAssertEqual(result, "read")
        XCTAssertEqual(startCalls, 1)
        XCTAssertEqual(stopCalls, 1)
    }

    func testSecurityScopedAccessStopsExactlyOnceWhenOperationThrows() {
        enum ReadFailure: Error { case failed }
        let url = URL(fileURLWithPath: "/tmp/failing.txt")
        var stopCalls = 0

        XCTAssertThrowsError(
            try SecurityScopedFileAccess.withAccess(
                to: url,
                startAccessing: { _ in true },
                stopAccessing: { _ in stopCalls += 1 },
                operation: { throw ReadFailure.failed }
            )
        ) { error in
            XCTAssertTrue(error is ReadFailure)
        }

        XCTAssertEqual(stopCalls, 1)
    }

    private func attachment(kind: AttachmentKind, mimeType: String) -> ChatAttachment {
        let data: Data
        switch mimeType {
        case "image/jpeg": data = Data([0xFF, 0xD8, 0xFF, 0xD9])
        case "image/png": data = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        case "image/gif": data = Data(base64Encoded: "R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7")!
        case "image/webp": data = Data("RIFF0000WEBP".utf8)
        case "video/mp4": data = Data([0, 0, 0, 16, 0x66, 0x74, 0x79, 0x70, 0, 0, 0, 0])
        case "video/webm": data = Data([0x1A, 0x45, 0xDF, 0xA3])
        case "video/mpeg": data = Data([0, 0, 1, 0xB3])
        case "application/pdf": data = Data("%PDF-1.7".utf8)
        case "text/plain", "text/markdown", "text/csv": data = Data("sample text".utf8)
        case "application/json": data = Data(#"{"ok":true}"#.utf8)
        case "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
             "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet":
            data = Data([0x50, 0x4B, 0x03, 0x04, 0x00])
        default: data = Data([0x01, 0x02, 0x03])
        }
        return ChatAttachment(
            fileName: "sample.\(kind.rawValue)",
            mimeType: mimeType,
            kind: kind,
            data: data
        )
    }
}
