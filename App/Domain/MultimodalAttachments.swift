import Foundation

enum ModalitySupport: String, Codable, CaseIterable, Hashable, Equatable, Sendable {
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

struct ChatAttachment: Identifiable, Codable, Equatable, Sendable {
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

    private enum CodingKeys: String, CodingKey {
        case id
        case fileName
        case mimeType
        case kind
        case data
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        fileName = try container.decode(String.self, forKey: .fileName)
            .precomposedStringWithCanonicalMapping
            .trimmingCharacters(in: .whitespacesAndNewlines)
        mimeType = try container.decode(String.self, forKey: .mimeType)
        kind = try container.decode(AttachmentKind.self, forKey: .kind)
        data = try container.decode(Data.self, forKey: .data)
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
              !fileName.contains("/"), !fileName.contains("\\"),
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
        guard Self.contentMatches(mimeType: mimeType.lowercased(), data: data) else {
            return .contentTypeMismatch
        }
        return nil
    }

    private static func contentMatches(mimeType: String, data: Data) -> Bool {
        switch mimeType {
        case "image/jpeg":
            return data.starts(with: [0xFF, 0xD8, 0xFF])
        case "image/png":
            return data.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        case "image/gif":
            return Self.isNonAnimatedGIF(data)
        case "image/webp":
            return data.count >= 12
                && data.prefix(4) == Data("RIFF".utf8)
                && data.subdata(in: 8..<12) == Data("WEBP".utf8)
        case "video/mp4", "video/quicktime":
            return data.count >= 12 && data.subdata(in: 4..<8) == Data("ftyp".utf8)
        case "video/webm":
            return data.starts(with: [0x1A, 0x45, 0xDF, 0xA3])
        case "video/mpeg":
            return data.starts(with: [0x00, 0x00, 0x01, 0xB3])
                || data.starts(with: [0x00, 0x00, 0x01, 0xBA])
        case "application/pdf":
            return data.starts(with: Array("%PDF-".utf8))
        case "text/plain", "text/markdown", "text/csv":
            return !data.contains(0) && String(data: data, encoding: .utf8) != nil
        case "application/json":
            guard !data.contains(0),
                  let _ = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
                return false
            }
            return true
        case "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
             "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet":
            return data.starts(with: [0x50, 0x4B, 0x03, 0x04])
        default:
            return false
        }
    }

    private static func isNonAnimatedGIF(_ data: Data) -> Bool {
        guard data.count >= 13 else { return false }
        let signature = data.prefix(6)
        guard signature == Data("GIF87a".utf8) || signature == Data("GIF89a".utf8) else {
            return false
        }

        var offset = 13
        let logicalScreenFlags = data[10]
        if logicalScreenFlags & 0x80 != 0 {
            let entries = 1 << (Int(logicalScreenFlags & 0x07) + 1)
            let tableBytes = entries * 3
            guard tableBytes <= data.count - offset else { return false }
            offset += tableBytes
        }

        var imageCount = 0
        func skipSubBlocks() -> Bool {
            while offset < data.count {
                let length = Int(data[offset])
                offset += 1
                if length == 0 { return true }
                guard length <= data.count - offset else { return false }
                offset += length
            }
            return false
        }

        while offset < data.count {
            let marker = data[offset]
            offset += 1
            switch marker {
            case 0x3B:
                return imageCount == 1 && offset == data.count
            case 0x21:
                guard offset < data.count else { return false }
                offset += 1
                guard skipSubBlocks() else { return false }
            case 0x2C:
                imageCount += 1
                guard imageCount == 1, data.count - offset >= 9 else { return false }
                let imageFlags = data[offset + 8]
                offset += 9
                if imageFlags & 0x80 != 0 {
                    let entries = 1 << (Int(imageFlags & 0x07) + 1)
                    let tableBytes = entries * 3
                    guard tableBytes <= data.count - offset else { return false }
                    offset += tableBytes
                }
                guard offset < data.count else { return false }
                offset += 1 // LZW minimum code size
                guard skipSubBlocks() else { return false }
            default:
                return false
            }
        }
        return false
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
    case contentTypeMismatch
    case fileTooLarge
    case tooManyAttachments
    case totalSizeExceeded
    case duplicateAttachment
    case unsupportedByModel(AttachmentKind)
    case capabilityUnknown(AttachmentKind)

    var errorDescription: String? {
        switch self {
        case .inaccessibleFile: return "Dosya için güvenli erişim izni alınamadı. Dosyayı yeniden seçin."
        case .emptyFileName: return "Dosya adı boş olamaz."
        case .invalidFileName: return "Dosya adı yol bileşeni, kontrol veya çift yönlü metin kontrol karakteri içeremez ve 255 UTF-8 baytını aşamaz."
        case .emptyFile: return "Boş dosya gönderilemez."
        case .invalidMimeType: return "Dosyanın MIME türü geçersiz."
        case .mimeTypeMismatch: return "Dosya uzantısı ve MIME türü eşleşmiyor."
        case .contentTypeMismatch: return "Dosya içeriği bildirilen MIME türüyle eşleşmiyor."
        case .fileTooLarge: return "Dosya uygulamanın 25 MB sınırını aşıyor."
        case .tooManyAttachments: return "Bir mesajda en fazla 10 ek gönderilebilir."
        case .totalSizeExceeded: return "Bir mesajdaki eklerin toplam boyutu 25 MB sınırını aşıyor."
        case .duplicateAttachment: return "Aynı içerik bir mesaja birden fazla kez eklenemez."
        case .unsupportedByModel(let kind):
            return "Seçilen model bu ek türünü desteklemiyor: \(kind.rawValue)."
        case .capabilityUnknown(let kind):
            return "Seçilen modelin bu ek türünü desteklediği doğrulanmadı: \(kind.rawValue)."
        }
    }
}

enum AttachmentCompatibility {
    /// Validates the complete draft before mutating UI or persistent state.
    static func validatedDraft(
        existing: [ChatAttachment],
        adding imported: [ChatAttachment]
    ) throws -> [ChatAttachment] {
        let candidate = existing + imported
        try validatePayloads(candidate)
        return candidate
    }

    static func validatePayloads(_ attachments: [ChatAttachment]) throws {
        guard attachments.count <= AttachmentLimits.maximumAttachmentsPerMessage else {
            throw AttachmentValidationError.tooManyAttachments
        }

        var totalBytes = 0
        for attachment in attachments {
            guard attachment.byteCount <= AttachmentLimits.maximumBytesPerFile else {
                throw AttachmentValidationError.fileTooLarge
            }
            let (sum, overflow) = totalBytes.addingReportingOverflow(attachment.byteCount)
            guard !overflow, sum <= AttachmentLimits.maximumTotalBytesPerMessage else {
                throw AttachmentValidationError.totalSizeExceeded
            }
            totalBytes = sum
        }

        var seenIdentifiers = Set<UUID>()
        var seenPayloads = Set<Data>()
        for attachment in attachments {
            if let error = attachment.validationError {
                throw error
            }
            guard seenIdentifiers.insert(attachment.id).inserted else {
                throw AttachmentValidationError.duplicateAttachment
            }
            guard seenPayloads.insert(attachment.data).inserted else {
                throw AttachmentValidationError.duplicateAttachment
            }
        }
    }

    static func validate(
        _ attachments: [ChatAttachment],
        for capabilities: ModelModalityCapabilities
    ) throws {
        try validatePayloads(attachments)
        for attachment in attachments {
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

enum BoundedFileReadError: Error, Equatable {
    case exceededLimit
}

enum BoundedFileReader {
    static func read(from url: URL, maximumBytes: Int) throws -> Data {
        guard maximumBytes >= 0 else { throw BoundedFileReadError.exceededLimit }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        var data = Data()
        while true {
            let remaining = maximumBytes - data.count
            let chunk = try handle.read(upToCount: min(64 * 1024, max(1, remaining + 1))) ?? Data()
            guard !chunk.isEmpty else { break }
            data.append(chunk)
            if data.count > maximumBytes {
                throw BoundedFileReadError.exceededLimit
            }
        }
        return data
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
