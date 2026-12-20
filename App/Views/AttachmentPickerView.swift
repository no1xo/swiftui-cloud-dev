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
            }
            .disabled(isDisabled || attachments.count >= AttachmentLimits.maximumAttachmentsPerMessage)

            if !attachments.isEmpty {
                ForEach(attachments) { attachment in
                    HStack(spacing: 8) {
                        Image(systemName: iconName(for: attachment.kind))
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(attachment.fileName)
                                .lineLimit(1)
                            Text(ByteCountFormatter.string(fromByteCount: Int64(attachment.byteCount), countStyle: .file))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        Button(role: .destructive) {
                            attachments.removeAll { $0.id == attachment.id }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                        }
                        .accessibilityLabel("\(attachment.fileName) ekini kaldır")
                    }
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
        do {
            let urls = try result.get()
            guard attachments.count + urls.count <= AttachmentLimits.maximumAttachmentsPerMessage else {
                throw AttachmentValidationError.tooManyAttachments
            }

            var imported: [ChatAttachment] = []
            var totalBytes = attachments.reduce(0) { $0 + $1.byteCount }
            for url in urls {
                let hasAccess = url.startAccessingSecurityScopedResource()
                defer {
                    if hasAccess { url.stopAccessingSecurityScopedResource() }
                }

                let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
                let size = (attributes[.size] as? NSNumber)?.intValue ?? 0
                guard size > 0 else {
                    throw AttachmentValidationError.emptyFile
                }
                guard size <= AttachmentLimits.maximumBytesPerFile else {
                    throw AttachmentValidationError.fileTooLarge
                }
                let (newTotal, overflow) = totalBytes.addingReportingOverflow(size)
                guard !overflow, newTotal <= AttachmentLimits.maximumTotalBytesPerMessage else {
                    throw AttachmentValidationError.totalSizeExceeded
                }
                totalBytes = newTotal

                let resourceType = try url.resourceValues(forKeys: [.contentTypeKey]).contentType
                    ?? UTType(filenameExtension: url.pathExtension)
                guard let resourceType,
                      let attachment = makeAttachment(url: url, type: resourceType) else {
                    throw AttachmentValidationError.invalidMimeType
                }
                if let validationError = attachment.validationError {
                    throw validationError
                }
                imported.append(attachment)
            }
            attachments.append(contentsOf: imported)
        } catch {
            errorMessage = error.localizedDescription
            isShowingError = true
        }
    }

    private func makeAttachment(url: URL, type: UTType) -> ChatAttachment? {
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

        guard let data = try? Data(contentsOf: url) else {
            return nil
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
