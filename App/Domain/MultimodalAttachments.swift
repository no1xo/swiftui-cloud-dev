import Foundation

enum ModalitySupport: String, Codable, Equatable, Sendable {
    case unknown
    case unsupported
    case supported
}

enum AttachmentKind: String, Codable, CaseIterable, Sendable {
    case image
    case video
    case document
}

struct ModelModalityCapabilities: Codable, Equatable, Sendable {
    var images: ModalitySupport
    var videos: ModalitySupport
    var documents: ModalitySupport

    static let unknown = ModelModalityCapabilities(
        images: .unknown,
        videos: .unknown,
        documents: .unknown
    )

    func support(for kind: AttachmentKind) -> ModalitySupport {
        switch kind {
        case .image: return images
        case .video: return videos
        case .document: return documents
        }
    }
}

struct ChatAttachment: Identifiable, Equatable, Sendable {
    let id: UUID
    var fileName: String
    var mimeType: String
    var kind: AttachmentKind
    var data: Data

    init(
        id: UUID = UUID(),
        fileName: String,
        mimeType: String,
        kind: AttachmentKind,
        data: Data
    ) {
        self.id = id
        self.fileName = fileName.precomposedStringWithCanonicalMapping
            .trimmingCharacters(in: .whitespacesAndNewlines)
        self.mimeType = mimeType
        self.kind = kind
        self.data = data
    }

    var byteCount: Int { data.count }

    var validationError: AttachmentValidationError? {
        guard !fileName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .emptyFileName
        }
        let bidiControlScalars: Set<UInt32> = [
            0x061C, 0x200E, 0x200F,
            0x202A, 0x202B, 0x202C, 0x202D, 0x202E,
            0x2066, 0x2067, 0x2068, 0x2069
        ]
        guard fileName != ".", fileName != "..",
              !fileName.contains("/"), !fileName.contains("\\\\"),
              fileName.utf8.count <= AttachmentLimits.maximumFileNameBytes,
              fileName.unicodeScalars.allSatisfy({
                  !CharacterSet.controlCharacters.contains($0)
                      && !bidiControlScalars.contains($0.value)
              }) else {
            return .invalidFileName
        }
        guard !data.isEmpty else {
            return .emptyFile
        }
        guard mimeType.contains("/") else {
            return .invalidMimeType
        }
        guard Self.mimeType(mimeType, matches: kind) else {
            return .mimeTypeMismatch
        }
        guard data.count <= AttachmentLimits.maximumBytesPerFile else {
            return .fileTooLarge
        }
        return nil
    }

    private static func mimeType(_ mimeType: String, matches kind: AttachmentKind) -> Bool {
        let normalized = mimeType.lowercased()
        switch kind {
        case .image:
            return normalized.hasPrefix("image/")
                && ["image/jpeg", "image/png", "image/webp", "image/gif"].contains(normalized)
        case .video:
            return normalized.hasPrefix("video/")
                && ["video/mp4", "video/quicktime", "video/webm", "video/mpeg"].contains(normalized)
        case .document:
            return [
                "application/pdf",
                "text/plain",
                "text/markdown",
                "text/csv",
                "application/json",
                "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
                "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
            ].contains(normalized)
        }
    }
}

enum AttachmentLimits {
    /// Conservative app-level limit; provider/model limits may be lower.
    static let maximumBytesPerFile = 25 * 1024 * 1024
    static let maximumFileNameBytes = 255
    static let maximumTotalBytesPerMessage = 25 * 1024 * 1024
    static let maximumAttachmentsPerMessage = 10
}

enum AttachmentValidationError: Error, Equatable, LocalizedError {
    case inaccessibleFile
    case emptyFileName
    case invalidFileName
    case emptyFile
    case invalidMimeType
    case mimeTypeMismatch
    case fileTooLarge
    case tooManyAttachments
    case totalSizeExceeded
    case unsupportedByModel(AttachmentKind)
    case capabilityUnknown(AttachmentKind)

    var errorDescription: String? {
        switch self {
        case .inaccessibleFile: return "Dosya için güvenli erişim izni alınamadı. Dosyayı yeniden seçin."
        case .emptyFileName: return "Dosya adı boş olamaz."
        case .invalidFileName: return "Dosya adı kontrol karakteri içeremez ve 255 baytı aşamaz."
        case .emptyFile: return "Boş dosya gönderilemez."
        case .invalidMimeType: return "Dosyanın MIME türü geçersiz."
        case .mimeTypeMismatch: return "Dosya uzantısı ve MIME türü eşleşmiyor."
        case .fileTooLarge: return "Dosya uygulamanın 25 MB sınırını aşıyor."
        case .tooManyAttachments: return "Bir mesajda en fazla 10 ek gönderilebilir."
        case .totalSizeExceeded: return "Bir mesajdaki eklerin toplam boyutu 25 MB sınırını aşıyor."
        case .unsupportedByModel(let kind):
            return "Seçilen model bu ek türünü desteklemiyor: \(kind.rawValue)."
        case .capabilityUnknown(let kind):
            return "Seçilen modelin bu ek türünü desteklediği doğrulanmadı: \(kind.rawValue)."
        }
    }
}

enum AttachmentCompatibility {
    static func validate(
        _ attachments: [ChatAttachment],
        for capabilities: ModelModalityCapabilities
    ) throws {
        guard attachments.count <= AttachmentLimits.maximumAttachmentsPerMessage else {
            throw AttachmentValidationError.tooManyAttachments
        }

        let totalBytes = attachments.reduce(into: 0) { total, attachment in
            let (sum, overflow) = total.addingReportingOverflow(attachment.byteCount)
            total = overflow ? Int.max : sum
        }
        guard totalBytes <= AttachmentLimits.maximumTotalBytesPerMessage else {
            throw AttachmentValidationError.totalSizeExceeded
        }

        for attachment in attachments {
            if let error = attachment.validationError {
                throw error
            }

            switch capabilities.support(for: attachment.kind) {
            case .supported:
                continue
            case .unsupported:
                throw AttachmentValidationError.unsupportedByModel(attachment.kind)
            case .unknown:
                throw AttachmentValidationError.capabilityUnknown(attachment.kind)
            }
        }
    }
}

/// Executes file operations only while a security-scoped URL is accessible.
enum SecurityScopedFileAccess {
    static func withAccess<T>(
        to url: URL,
        startAccessing: (URL) -> Bool,
        stopAccessing: (URL) -> Void,
        operation: () throws -> T
    ) throws -> T {
        guard startAccessing(url) else {
            throw AttachmentValidationError.inaccessibleFile
        }
        defer { stopAccessing(url) }
        return try operation()
    }
}
