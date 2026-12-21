import Foundation
@testable import SwiftUICloudDev

enum PersistencePrototypeError: Error, Equatable {
    case invalidArchive
    case unsupportedArchiveVersion(Int)
    case importWouldOverwrite
    case storeUnavailable
    case invalidStoredConversation
    case unsupportedStoreVersion(Int)
    case sqliteFailure(Int32, String)
}

struct PersistencePrototypeArchive: Codable {
    static let currentVersion = 1
    static let maximumBytes = 64 * 1_024 * 1_024

    let version: Int
    let conversations: [Conversation]

    static func encode(_ conversations: [Conversation]) throws -> Data {
        let ordered = conversations.sorted { $0.id.uuidString < $1.id.uuidString }
        guard ordered.allSatisfy({ $0.validationError == nil }),
              Set(ordered.map(\.id)).count == ordered.count else {
            throw PersistencePrototypeError.invalidArchive
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .millisecondsSince1970
        let data = try encoder.encode(
            PersistencePrototypeArchive(version: currentVersion, conversations: ordered)
        )
        guard data.count <= maximumBytes else {
            throw PersistencePrototypeError.invalidArchive
        }
        return data
    }

    static func decode(_ data: Data) throws -> [Conversation] {
        guard data.count <= maximumBytes else {
            throw PersistencePrototypeError.invalidArchive
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        let archive = try decoder.decode(PersistencePrototypeArchive.self, from: data)
        guard archive.version == currentVersion else {
            throw PersistencePrototypeError.unsupportedArchiveVersion(archive.version)
        }

        let conversations = archive.conversations
        guard conversations.allSatisfy({ $0.validationError == nil }),
              Set(conversations.map(\.id)).count == conversations.count else {
            throw PersistencePrototypeError.invalidArchive
        }
        return conversations
    }
}

protocol PersistenceBackendPrototype: ConversationRepository {
    var backendName: String { get async }
    var recoveryStrategy: String { get async }

    func exportArchive() async throws -> Data
    func importArchive(_ data: Data, replacingExisting: Bool) async throws
    func simulateInterruptedWrite(_ conversation: Conversation) async throws
    func recoverySnapshot() async throws -> Data
    func recoverFromCorruption(using snapshot: Data) async throws
    func integrityCheck() async throws -> Bool
    func schemaVersion() async throws -> Int
}
