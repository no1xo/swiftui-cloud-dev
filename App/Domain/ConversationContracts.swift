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

    init(
        id: UUID = UUID(),
        role: ConversationMessageRole,
        content: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.createdAt = createdAt
    }

    var validationError: String? {
        guard content.utf8.count <= Self.maximumContentBytes else {
            return "Message content exceeds the maximum supported size."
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
        guard Set(messages.map(\\.id)).count == messages.count else {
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
}

/// Supplies model-specific token accounting, including any role/message framing
/// overhead required by the target inference backend.
protocol ConversationTokenCounting: Sendable {
    func tokenCount(for messages: [ConversationMessage]) throws -> Int
}

struct ConversationContextSelection: Equatable, Sendable {
    let messages: [ConversationMessage]
    let omittedMessageIDs: [UUID]
    let tokenCount: Int
}

enum ConversationContextError: Error, Equatable {
    case invalidTokenBudget
    case invalidTokenCount
    case requiredMessagesExceedBudget
}

/// Keeps every system message and the newest contiguous suffix of the remaining
/// history. The tokenizer is injected because tokenization is model-specific.
enum ConversationContextPlanner {
    static func select(
        from messages: [ConversationMessage],
        maximumTokens: Int,
        tokenCounter: any ConversationTokenCounting
    ) throws -> ConversationContextSelection {
        guard maximumTokens > 0 else {
            throw ConversationContextError.invalidTokenBudget
        }

        guard !messages.isEmpty else {
            return ConversationContextSelection(
                messages: [],
                omittedMessageIDs: [],
                tokenCount: 0
            )
        }

        let systemIndices = messages.indices.filter { messages[$0].role == .system }
        let latestNonSystemIndex = messages.indices.last {
            messages[$0].role != .system
        }
        var selectedIndices = systemIndices
        if let latestNonSystemIndex {
            selectedIndices.append(latestNonSystemIndex)
        }
        selectedIndices.sort()

        let requiredMessages = selectedIndices.map { messages[$0] }
        let requiredTokenCount = try validatedTokenCount(
            for: requiredMessages,
            tokenCounter: tokenCounter
        )
        guard requiredTokenCount <= maximumTokens else {
            throw ConversationContextError.requiredMessagesExceedBudget
        }

        if let latestNonSystemIndex {
            for index in messages.indices.reversed() {
                guard index < latestNonSystemIndex,
                      messages[index].role != .system,
                      !selectedIndices.contains(index) else {
                    continue
                }

                let candidateIndices = (selectedIndices + [index]).sorted()
                let candidateMessages = candidateIndices.map { messages[$0] }
                let candidateTokenCount = try validatedTokenCount(
                    for: candidateMessages,
                    tokenCounter: tokenCounter
                )
                guard candidateTokenCount <= maximumTokens else {
                    break
                }
                selectedIndices = candidateIndices
            }
        }

        let selectedSet = Set(selectedIndices)
        let selectedMessages = selectedIndices.map { messages[$0] }
        let omittedIDs = messages.indices.compactMap { index in
            selectedSet.contains(index) ? nil : messages[index].id
        }
        let finalTokenCount = try validatedTokenCount(
            for: selectedMessages,
            tokenCounter: tokenCounter
        )

        return ConversationContextSelection(
            messages: selectedMessages,
            omittedMessageIDs: omittedIDs,
            tokenCount: finalTokenCount
        )
    }

    private static func validatedTokenCount(
        for messages: [ConversationMessage],
        tokenCounter: any ConversationTokenCounting
    ) throws -> Int {
        let count = try tokenCounter.tokenCount(for: messages)
        guard count >= 0 else {
            throw ConversationContextError.invalidTokenCount
        }
        return count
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
