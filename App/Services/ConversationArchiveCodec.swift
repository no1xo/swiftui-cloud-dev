import Foundation

enum ConversationArchiveCodecError: Error, Equatable {
    case invalidConversation(String)
    case corruptedArchive
    case unsupportedSchemaVersion(Int)
    case archiveTooLarge
}

/// The stable JSON interchange format shared by the legacy file repository
/// and the SQLite repository. Changing this schema requires an explicit migration.
enum ConversationArchiveCodec {
    static let currentSchemaVersion = 1
    static let maximumArchiveBytes = 64 * 1_024 * 1_024

    private struct Archive: Codable {
        let schemaVersion: Int
        let conversations: [Conversation]
    }

    static func encode(_ conversations: [Conversation]) throws -> Data {
        let ordered = conversations.sorted {
            $0.id.uuidString < $1.id.uuidString
        }
        var identifiers = Set<UUID>()
        for conversation in ordered {
            if let reason = conversation.validationError {
                throw ConversationArchiveCodecError.invalidConversation(reason)
            }
            guard identifiers.insert(conversation.id).inserted else {
                throw ConversationArchiveCodecError.corruptedArchive
            }
        }

        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(
                Archive(schemaVersion: currentSchemaVersion, conversations: ordered)
            )
            guard data.count <= maximumArchiveBytes else {
                throw ConversationArchiveCodecError.archiveTooLarge
            }
            return data
        } catch let error as ConversationArchiveCodecError {
            throw error
        } catch {
            throw ConversationArchiveCodecError.corruptedArchive
        }
    }

    static func decode(_ data: Data) throws -> [Conversation] {
        guard data.count <= maximumArchiveBytes else {
            throw ConversationArchiveCodecError.archiveTooLarge
        }

        do {
            let archive = try JSONDecoder().decode(Archive.self, from: data)
            guard archive.schemaVersion == currentSchemaVersion else {
                throw ConversationArchiveCodecError.unsupportedSchemaVersion(archive.schemaVersion)
            }

            var identifiers = Set<UUID>()
            for conversation in archive.conversations {
                guard conversation.validationError == nil,
                      identifiers.insert(conversation.id).inserted else {
                    throw ConversationArchiveCodecError.corruptedArchive
                }
            }
            return archive.conversations
        } catch let error as ConversationArchiveCodecError {
            throw error
        } catch {
            throw ConversationArchiveCodecError.corruptedArchive
        }
    }
}
