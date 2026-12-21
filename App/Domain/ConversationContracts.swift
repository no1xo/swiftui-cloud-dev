import Foundation

enum ConversationMessageRole: String, Codable, CaseIterable, Sendable {
    case system
    case user
    case assistant
    case tool
}

struct ConversationMessage: Identifiable, Codable, Equatable, Sendable {
    static let maximumContentBytes = 1_048_576

    let id: UUID
    let role: ConversationMessageRole
    let content: String
    let createdAt: Date
    var attachments: [ChatAttachment]

    init(
        id: UUID = UUID(),
        role: ConversationMessageRole,
        content: String,
        createdAt: Date = Date(),
        attachments: [ChatAttachment] = []
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.createdAt = createdAt
        self.attachments = attachments
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case role
        case content
        case createdAt
        case attachments
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        role = try container.decode(ConversationMessageRole.self, forKey: .role)
        content = try container.decode(String.self, forKey: .content)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        // Older V1 archives predate attachments; absence is an empty list.
        attachments = try container.decodeIfPresent([ChatAttachment].self, forKey: .attachments) ?? []
    }

    var validationError: String? {
        guard content.utf8.count <= Self.maximumContentBytes else {
            return "Message content exceeds the maximum supported size."
        }
        guard attachments.count <= AttachmentLimits.maximumAttachmentsPerMessage else {
            return AttachmentValidationError.tooManyAttachments.localizedDescription
        }
        var totalBytes = 0
        var payloads = Set<Data>()
        for attachment in attachments {
            if let error = attachment.validationError {
                return error.localizedDescription
            }
            let (sum, overflow) = totalBytes.addingReportingOverflow(attachment.byteCount)
            guard !overflow, sum <= AttachmentLimits.maximumTotalBytesPerMessage else {
                return AttachmentValidationError.totalSizeExceeded.localizedDescription
            }
            totalBytes = sum
            guard payloads.insert(attachment.data).inserted else {
                return AttachmentValidationError.duplicateAttachment.localizedDescription
            }
        }
        return nil
    }
}

struct Conversation: Identifiable, Codable, Equatable, Sendable {
    static let maximumTitleBytes = 800

    let id: UUID
    var title: String
    let createdAt: Date
    var updatedAt: Date
    private(set) var messages: [ConversationMessage]

    init(
        id: UUID = UUID(),
        title: String = "New conversation",
        createdAt: Date = Date(),
        updatedAt: Date? = nil,
        messages: [ConversationMessage] = []
    ) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
        self.messages = messages
    }

    mutating func append(_ message: ConversationMessage) {
        messages.append(message)
        updatedAt = max(updatedAt, message.createdAt)
    }

    var validationError: String? {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return "Conversation title cannot be empty."
        }
        guard title.utf8.count <= Self.maximumTitleBytes else {
            return "Conversation title exceeds the maximum supported size."
        }
        guard Set(messages.map(\.id)).count == messages.count else {
            return "Conversation message identifiers must be unique."
        }
        if let invalidMessage = messages.first(where: { $0.validationError != nil }) {
            return invalidMessage.validationError
        }
        return nil
    }
}

struct ConversationSummary: Identifiable, Equatable, Sendable {
    let id: UUID
    let title: String
    let updatedAt: Date
    let messageCount: Int

    init(_ conversation: Conversation) {
        id = conversation.id
        title = conversation.title
        updatedAt = conversation.updatedAt
        messageCount = conversation.messages.count
    }

    init(id: UUID, title: String, updatedAt: Date, messageCount: Int) {
        self.id = id
        self.title = title
        self.updatedAt = updatedAt
        self.messageCount = messageCount
    }
}

enum ConversationSessionState: String, Codable, Sendable {
    case idle
    case running
    case awaitingToolApproval
    case failed
}

struct ConversationSession: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let conversationID: UUID
    var state: ConversationSessionState
    var activeRequestID: UUID?
    let createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        conversationID: UUID,
        state: ConversationSessionState = .idle,
        activeRequestID: UUID? = nil,
        createdAt: Date = Date(),
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.conversationID = conversationID
        self.state = state
        self.activeRequestID = activeRequestID
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
    }

    var validationError: String? {
        switch state {
        case .running, .awaitingToolApproval:
            guard activeRequestID != nil else {
                return "An active session state requires an active request identifier."
            }
        case .idle, .failed:
            guard activeRequestID == nil else {
                return "An inactive session state cannot retain an active request identifier."
            }
        }
        return nil
    }
}
