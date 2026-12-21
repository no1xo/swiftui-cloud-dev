import Foundation
import SwiftData
@testable import SwiftUICloudDev

enum SwiftDataPrototypeSchemaV1: VersionedSchema {
    static var versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] {
        [ConversationRecord.self, MessageRecord.self]
    }

    @Model
    final class ConversationRecord {
        @Attribute(.unique) var id: String
        var title: String
        var createdAt: Date
        var updatedAt: Date
        var messageCount: Int

        init(
            id: String,
            title: String,
            createdAt: Date,
            updatedAt: Date,
            messageCount: Int
        ) {
            self.id = id
            self.title = title
            self.createdAt = createdAt
            self.updatedAt = updatedAt
            self.messageCount = messageCount
        }
    }

    @Model
    final class MessageRecord {
        @Attribute(.unique) var id: String
        var conversationID: String
        var role: String
        var content: String
        var createdAt: Date

        init(
            id: String,
            conversationID: String,
            role: String,
            content: String,
            createdAt: Date
        ) {
            self.id = id
            self.conversationID = conversationID
            self.role = role
            self.content = content
            self.createdAt = createdAt
        }
    }
}

enum SwiftDataPrototypeSchemaV2: VersionedSchema {
    static var versionIdentifier = Schema.Version(2, 0, 0)
    static var models: [any PersistentModel.Type] {
        [ConversationRecord.self, MessageRecord.self]
    }

    @Model
    final class ConversationRecord {
        @Attribute(.unique) var id: String
        var title: String
        var createdAt: Date
        var updatedAt: Date
        var messageCount: Int

        init(
            id: String,
            title: String,
            createdAt: Date,
            updatedAt: Date,
            messageCount: Int
        ) {
            self.id = id
            self.title = title
            self.createdAt = createdAt
            self.updatedAt = updatedAt
            self.messageCount = messageCount
        }
    }

    @Model
    final class MessageRecord {
        @Attribute(.unique) var id: String
        var conversationID: String
        var role: String
        var content: String
        var createdAt: Date
        var ordinal: Int = 0

        init(
            id: String,
            conversationID: String,
            role: String,
            content: String,
            createdAt: Date,
            ordinal: Int = 0
        ) {
            self.id = id
            self.conversationID = conversationID
            self.role = role
            self.content = content
            self.createdAt = createdAt
            self.ordinal = ordinal
        }
    }
}

enum SwiftDataPrototypeMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [SwiftDataPrototypeSchemaV1.self, SwiftDataPrototypeSchemaV2.self]
    }

    static var stages: [MigrationStage] {
        [
            .custom(
                fromVersion: SwiftDataPrototypeSchemaV1.self,
                toVersion: SwiftDataPrototypeSchemaV2.self,
                willMigrate: nil,
                didMigrate: { context in
                    let records = try context.fetch(
                        FetchDescriptor<SwiftDataPrototypeSchemaV2.MessageRecord>()
                    )
                    let grouped = Dictionary(grouping: records, by: \.conversationID)
                    for messages in grouped.values {
                        let ordered = messages.sorted {
                            if $0.createdAt != $1.createdAt {
                                return $0.createdAt < $1.createdAt
                            }
                            return $0.id < $1.id
                        }
                        for (ordinal, message) in ordered.enumerated() {
                            message.ordinal = ordinal
                        }
                    }
                    try context.save()
                }
            )
        ]
    }
}

actor SwiftDataConversationRepositoryPrototype: PersistenceBackendPrototype {
    var backendName: String { "SwiftData" }
    var recoveryStrategy: String {
        "Portable archive rebuild; no low-level store backup or integrity API is used."
    }

    private let storeDirectory: URL
    private let storeURL: URL
    private var container: ModelContainer?
    private var context: ModelContext?

    init(storeDirectory: URL) throws {
        self.storeDirectory = storeDirectory
        self.storeURL = storeDirectory.appendingPathComponent("SwiftDataPrototype.store")
        try FileManager.default.createDirectory(
            at: storeDirectory,
            withIntermediateDirectories: true
        )
        let schema = Schema(versionedSchema: SwiftDataPrototypeSchemaV2.self)
        let configuration = ModelConfiguration(schema: schema, url: storeURL)
        let newContainer = try ModelContainer(
            for: schema,
            migrationPlan: SwiftDataPrototypeMigrationPlan.self,
            configurations: [configuration]
        )
        let newContext = ModelContext(newContainer)
        newContext.autosaveEnabled = false
        container = newContainer
        context = newContext
    }

    static func seedVersionOneStore(
        storeDirectory: URL,
        conversation: Conversation
    ) throws {
        try FileManager.default.createDirectory(
            at: storeDirectory,
            withIntermediateDirectories: true
        )
        let storeURL = storeDirectory.appendingPathComponent("SwiftDataPrototype.store")
        let schema = Schema(versionedSchema: SwiftDataPrototypeSchemaV1.self)
        let configuration = ModelConfiguration(schema: schema, url: storeURL)
        let container = try ModelContainer(
            for: schema,
            configurations: [configuration]
        )
        let context = ModelContext(container)
        context.autosaveEnabled = false

        let conversationRecord = SwiftDataPrototypeSchemaV1.ConversationRecord(
            id: conversation.id.uuidString,
            title: conversation.title,
            createdAt: conversation.createdAt,
            updatedAt: conversation.updatedAt,
            messageCount: conversation.messages.count
        )
        context.insert(conversationRecord)

        for message in conversation.messages {
            context.insert(
                SwiftDataPrototypeSchemaV1.MessageRecord(
                    id: message.id.uuidString,
                    conversationID: conversation.id.uuidString,
                    role: message.role.rawValue,
                    content: message.content,
                    createdAt: message.createdAt
                )
            )
        }
        try context.save()
    }

    func conversation(id: UUID) async throws -> Conversation? {
        guard let record = try fetchConversationRecord(id: id) else { return nil }
        return try makeConversation(from: record)
    }

    func summaries() async throws -> [ConversationSummary] {
        let records = try requireContext().fetch(
            FetchDescriptor<SwiftDataPrototypeSchemaV2.ConversationRecord>()
        )
        let ordered = records.sorted {
            if $0.updatedAt != $1.updatedAt { return $0.updatedAt > $1.updatedAt }
            return $0.id < $1.id
        }
        return try ordered.map { record in
            guard let id = UUID(uuidString: record.id) else {
                throw PersistencePrototypeError.invalidStoredConversation
            }
            guard !record.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  record.title.utf8.count <= Conversation.maximumTitleBytes,
                  record.messageCount >= 0 else {
                throw PersistencePrototypeError.invalidStoredConversation
            }
            return ConversationSummary(
                id: id,
                title: record.title,
                updatedAt: record.updatedAt,
                messageCount: record.messageCount
            )
        }
    }

    func save(_ conversation: Conversation) async throws {
        guard conversation.validationError == nil else {
            throw PersistencePrototypeError.invalidStoredConversation
        }
        let context = try requireContext()

        do {
            let existing = try fetchConversationRecord(id: conversation.id)
            let record: SwiftDataPrototypeSchemaV2.ConversationRecord
            if let existing {
                record = existing
                for message in try fetchMessageRecords(conversationID: conversation.id) {
                    context.delete(message)
                }
                record.title = conversation.title
                record.createdAt = conversation.createdAt
                record.updatedAt = conversation.updatedAt
                record.messageCount = conversation.messages.count
            } else {
                record = SwiftDataPrototypeSchemaV2.ConversationRecord(
                    id: conversation.id.uuidString,
                    title: conversation.title,
                    createdAt: conversation.createdAt,
                    updatedAt: conversation.updatedAt,
                    messageCount: conversation.messages.count
                )
                context.insert(record)
            }

            for (ordinal, message) in conversation.messages.enumerated() {
                context.insert(
                    SwiftDataPrototypeSchemaV2.MessageRecord(
                        id: message.id.uuidString,
                        conversationID: conversation.id.uuidString,
                        role: message.role.rawValue,
                        content: message.content,
                        createdAt: message.createdAt,
                        ordinal: ordinal
                    )
                )
            }
            if context.hasChanges { try context.save() }
        } catch {
            context.rollback()
            throw error
        }
    }

    func deleteConversation(id: UUID) async throws {
        let context = try requireContext()
        do {
            for message in try fetchMessageRecords(conversationID: id) {
                context.delete(message)
            }
            if let record = try fetchConversationRecord(id: id) {
                context.delete(record)
            }
            if context.hasChanges { try context.save() }
        } catch {
            context.rollback()
            throw error
        }
    }

    func exportArchive() async throws -> Data {
        try PersistencePrototypeArchive.encode(allConversations())
    }

    func importArchive(_ data: Data, replacingExisting: Bool) async throws {
        let imported = try PersistencePrototypeArchive.decode(data)
        let context = try requireContext()
        let existing = try context.fetch(
            FetchDescriptor<SwiftDataPrototypeSchemaV2.ConversationRecord>()
        )
        guard replacingExisting || existing.isEmpty else {
            throw PersistencePrototypeError.importWouldOverwrite
        }

        do {
            if replacingExisting {
                for message in try context.fetch(
                    FetchDescriptor<SwiftDataPrototypeSchemaV2.MessageRecord>()
                ) {
                    context.delete(message)
                }
                for record in existing {
                    context.delete(record)
                }
            }
            for conversation in imported {
                try insert(conversation, into: context)
            }
            if context.hasChanges { try context.save() }
        } catch {
            context.rollback()
            throw error
        }
    }

    func simulateInterruptedWrite(_ conversation: Conversation) async throws {
        let context = try requireContext()
        guard try fetchConversationRecord(id: conversation.id) == nil else {
            throw PersistencePrototypeError.invalidStoredConversation
        }
        try insert(conversation, into: context)
        context.rollback()
        guard try fetchConversationRecord(id: conversation.id) == nil else {
            throw PersistencePrototypeError.invalidStoredConversation
        }
    }

    func recoverySnapshot() async throws -> Data {
        try await exportArchive()
    }

    func recoverFromCorruption(using snapshot: Data) async throws {
        _ = try PersistencePrototypeArchive.decode(snapshot)
        context = nil
        container = nil

        try Data("corrupt-swiftdata-store".utf8).write(to: storeURL, options: .atomic)
        do {
            try openStore()
            if let current = try? PersistencePrototypeArchive.encode(allConversations()),
               current == snapshot {
                return
            }
        } catch {
            // A corrupt store may fail to open; rebuild from the portable snapshot below.
        }

        context = nil
        container = nil
        try FileManager.default.removeItem(at: storeDirectory)
        try FileManager.default.createDirectory(
            at: storeDirectory,
            withIntermediateDirectories: true
        )
        try openStore()
        try await importArchive(snapshot, replacingExisting: true)
    }

    func integrityCheck() async throws -> Bool {
        let conversations = try allConversations()
        return conversations.allSatisfy { $0.validationError == nil }
            && Set(conversations.map(\.id)).count == conversations.count
    }

    func schemaVersion() async throws -> Int { 2 }

    private func openStore() throws {
        let schema = Schema(versionedSchema: SwiftDataPrototypeSchemaV2.self)
        let configuration = ModelConfiguration(schema: schema, url: storeURL)
        let newContainer = try ModelContainer(
            for: schema,
            migrationPlan: SwiftDataPrototypeMigrationPlan.self,
            configurations: [configuration]
        )
        let newContext = ModelContext(newContainer)
        newContext.autosaveEnabled = false
        container = newContainer
        context = newContext
    }

    private func requireContext() throws -> ModelContext {
        guard let context else { throw PersistencePrototypeError.storeUnavailable }
        return context
    }

    private func fetchConversationRecord(
        id: UUID
    ) throws -> SwiftDataPrototypeSchemaV2.ConversationRecord? {
        let key = id.uuidString
        let descriptor = FetchDescriptor<SwiftDataPrototypeSchemaV2.ConversationRecord>(
            predicate: #Predicate { $0.id == key }
        )
        return try requireContext().fetch(descriptor).first
    }

    private func fetchMessageRecords(
        conversationID: UUID
    ) throws -> [SwiftDataPrototypeSchemaV2.MessageRecord] {
        let key = conversationID.uuidString
        let descriptor = FetchDescriptor<SwiftDataPrototypeSchemaV2.MessageRecord>(
            predicate: #Predicate { $0.conversationID == key },
            sortBy: [
                SortDescriptor(\.ordinal, order: .forward),
                SortDescriptor(\.id, order: .forward)
            ]
        )
        return try requireContext().fetch(descriptor)
    }

    private func makeConversation(
        from record: SwiftDataPrototypeSchemaV2.ConversationRecord
    ) throws -> Conversation {
        guard let id = UUID(uuidString: record.id) else {
            throw PersistencePrototypeError.invalidStoredConversation
        }
        let messages = try fetchMessageRecords(conversationID: id).map { record in
            guard let messageID = UUID(uuidString: record.id),
                  let role = ConversationMessageRole(rawValue: record.role) else {
                throw PersistencePrototypeError.invalidStoredConversation
            }
            return ConversationMessage(
                id: messageID,
                role: role,
                content: record.content,
                createdAt: record.createdAt
            )
        }
        let conversation = Conversation(
            id: id,
            title: record.title,
            createdAt: record.createdAt,
            updatedAt: record.updatedAt,
            messages: messages
        )
        guard conversation.validationError == nil,
              conversation.messages.count == record.messageCount else {
            throw PersistencePrototypeError.invalidStoredConversation
        }
        return conversation
    }

    private func allConversations() throws -> [Conversation] {
        let records = try requireContext().fetch(
            FetchDescriptor<SwiftDataPrototypeSchemaV2.ConversationRecord>()
        )
        return try records.map { try makeConversation(from: $0) }
    }

    private func insert(
        _ conversation: Conversation,
        into context: ModelContext
    ) throws {
        guard conversation.validationError == nil else {
            throw PersistencePrototypeError.invalidStoredConversation
        }
        context.insert(
            SwiftDataPrototypeSchemaV2.ConversationRecord(
                id: conversation.id.uuidString,
                title: conversation.title,
                createdAt: conversation.createdAt,
                updatedAt: conversation.updatedAt,
                messageCount: conversation.messages.count
            )
        )
        for (ordinal, message) in conversation.messages.enumerated() {
            context.insert(
                SwiftDataPrototypeSchemaV2.MessageRecord(
                    id: message.id.uuidString,
                    conversationID: conversation.id.uuidString,
                    role: message.role.rawValue,
                    content: message.content,
                    createdAt: message.createdAt,
                    ordinal: ordinal
                )
            )
        }
    }
}
