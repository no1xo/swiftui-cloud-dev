import SwiftUI
import UniformTypeIdentifiers

struct AttachmentPickerView: View {
    @Binding var attachments: [ChatAttachment]
    var isDisabled = false

    @State private var isPresentingImporter = false
    @State private var errorMessage: String?
    @State private var isShowingError = false

    private let allowedTypes: [UTType] = [
        .image, .movie, .pdf, .plainText, .text, .commaSeparatedText, .json,
        UTType(filenameExtension: "md") ?? .plainText,
        UTType(filenameExtension: "docx") ?? .data,
        UTType(filenameExtension: "xlsx") ?? .data
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                isPresentingImporter = true
            } label: {
                Label("Dosya, görsel veya video ekle", systemImage: "paperclip")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .disabled(isDisabled || attachments.count >= AttachmentLimits.maximumAttachmentsPerMessage)
            .accessibilityLabel("Dosya, görsel veya video ekle")
            .accessibilityHint("Mesaja en fazla \(AttachmentLimits.maximumAttachmentsPerMessage) dosya ekleyebilirsiniz.")
            .accessibilityIdentifier("chat.addAttachment")

            if !attachments.isEmpty {
                ForEach(attachments) { attachment in
                    HStack(spacing: 10) {
                        Image(systemName: iconName(for: attachment.kind))
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 36, height: 36)
                            .background(Color.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(attachment.fileName)
                                .accessibilityLabel("Ek dosya: \(attachment.fileName)")
                            Text(ByteCountFormatter.string(fromByteCount: Int64(attachment.byteCount), countStyle: .file))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        Button(role: .destructive) {
                            attachments.removeAll { $0.id == attachment.id }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .frame(minWidth: 44, minHeight: 44)
                        }
                        .accessibilityLabel("\(attachment.fileName) ekini kaldır")
                        .accessibilityIdentifier("chat.removeAttachment.\(attachment.id.uuidString)")
                    }
                    .padding(8)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityElement(children: .contain)
                }
            }
        }
        .fileImporter(
            isPresented: $isPresentingImporter,
            allowedContentTypes: allowedTypes,
            allowsMultipleSelection: true,
            onCompletion: importFiles
        )
        .alert("Dosya eklenemedi", isPresented: $isShowingError) {
            Button("Tamam", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "Bilinmeyen hata.")
        }
    }

    private func importFiles(_ result: Result<[URL], Error>) {
        if case .failure(let error) = result,
           (error as NSError).code == NSUserCancelledError {
            return
        }
        do {
            let urls = try result.get()
            guard attachments.count + urls.count <= AttachmentLimits.maximumAttachmentsPerMessage else {
                throw AttachmentValidationError.tooManyAttachments
            }

            var imported: [ChatAttachment] = []
            var totalBytes = attachments.reduce(into: 0) { total, item in
                let (sum, overflow) = total.addingReportingOverflow(item.byteCount)
                total = overflow ? Int.max : sum
            }

            for url in urls {
                let remainingMessageBytes = AttachmentLimits.maximumTotalBytesPerMessage - totalBytes
                guard remainingMessageBytes > 0 else {
                    throw AttachmentValidationError.totalSizeExceeded
                }

                let attachment = try SecurityScopedFileAccess.withAccess(
                    to: url,
                    startAccessing: { $0.startAccessingSecurityScopedResource() },
                    stopAccessing: { $0.stopAccessingSecurityScopedResource() }
                ) {
                    let resourceType = try url.resourceValues(forKeys: [.contentTypeKey]).contentType
                        ?? UTType(filenameExtension: url.pathExtension)
                    guard let resourceType else {
                        throw AttachmentValidationError.invalidMimeType
                    }

                    let readLimit = min(AttachmentLimits.maximumBytesPerFile, remainingMessageBytes)
                    let data = try readBoundedData(from: url, maximumBytes: readLimit)
                    guard !data.isEmpty else {
                        throw AttachmentValidationError.emptyFile
                    }
                    guard data.count <= remainingMessageBytes else {
                        throw AttachmentValidationError.totalSizeExceeded
                    }

                    guard let attachment = makeAttachment(url: url, type: resourceType, data: data) else {
                        throw AttachmentValidationError.invalidMimeType
                    }
                    if let validationError = attachment.validationError {
                        throw validationError
                    }
                    return attachment
                }

                let (newTotal, overflow) = totalBytes.addingReportingOverflow(attachment.byteCount)
                guard !overflow, newTotal <= AttachmentLimits.maximumTotalBytesPerMessage else {
                    throw AttachmentValidationError.totalSizeExceeded
                }
                totalBytes = newTotal
                imported.append(attachment)
            }
            attachments = try AttachmentCompatibility.validatedDraft(
                existing: attachments,
                adding: imported
            )
        } catch {
            errorMessage = UserFacingErrorMessage.message(
                for: error,
                fallback: "Dosya eklenemedi. Ayrıntılar gizlilik nedeniyle gösterilmedi."
            )
            isShowingError = true
        }
    }

    private func readBoundedData(from url: URL, maximumBytes: Int) throws -> Data {
        do {
            return try BoundedFileReader.read(from: url, maximumBytes: maximumBytes)
        } catch BoundedFileReadError.exceededLimit {
            throw maximumBytes == AttachmentLimits.maximumBytesPerFile
                ? AttachmentValidationError.fileTooLarge
                : AttachmentValidationError.totalSizeExceeded
        }
    }

    private func makeAttachment(url: URL, type: UTType, data: Data) -> ChatAttachment? {
        let mimeType = type.preferredMIMEType ?? "application/octet-stream"
        let normalized = mimeType.lowercased()
        let kind: AttachmentKind

        if type.conforms(to: .image) {
            kind = .image
        } else if type.conforms(to: .movie) || normalized.hasPrefix("video/") {
            kind = .video
        } else {
            kind = .document
        }

        return ChatAttachment(
            fileName: url.lastPathComponent,
            mimeType: normalized,
            kind: kind,
            data: data
        )
    }

    private func iconName(for kind: AttachmentKind) -> String {
        switch kind {
        case .image: return "photo"
        case .video: return "video"
        case .document: return "doc.text"
        }
    }
}
