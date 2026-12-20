import Foundation

enum ToolApprovalRequirement: Equatable, Sendable {
    case none
    case userConfirmation
}

struct PreparedToolCall: Equatable, Sendable {
    let call: ToolCall
    let capability: ToolCapability
    let approvalRequirement: ToolApprovalRequirement
}

enum ToolCallGateError: Error, Equatable {
    case toolUseNotEnabled
    case tooManyCalls
    case duplicateCallID
    case invalidCallID
    case repeatedCall
}

/// Validates model-proposed calls and classifies their approval requirement.
/// This gate deliberately does not execute tools or grant user approval.
struct ToolCallGate {
    static let maximumCallsPerResponse = 8
    static let maximumCallIDBytes = 128

    private let validator = ToolSchemaValidator()

    func prepare(
        _ calls: [ToolCall],
        registeredTools: [ToolDefinition],
        toolUseEnabled: Bool,
        previouslySeenFingerprints: Set<String> = []
    ) throws -> [PreparedToolCall] {
        guard toolUseEnabled else {
            if calls.isEmpty { return [] }
            throw ToolCallGateError.toolUseNotEnabled
        }
        guard calls.count <= Self.maximumCallsPerResponse else {
            throw ToolCallGateError.tooManyCalls
        }

        var definitionsByName: [String: ToolDefinition] = [:]
        for definition in registeredTools {
            guard definition.isValid,
                  definitionsByName[definition.name] == nil else {
                throw ToolValidationError.invalidDefinition
            }
            definitionsByName[definition.name] = definition
        }

        var seenCallIDs = Set<String>()
        var seenFingerprints = previouslySeenFingerprints
        var prepared: [PreparedToolCall] = []
        prepared.reserveCapacity(calls.count)

        for call in calls {
            guard !call.callID.isEmpty,
                  call.callID.utf8.count <= Self.maximumCallIDBytes else {
                throw ToolCallGateError.invalidCallID
            }
            guard seenCallIDs.insert(call.callID).inserted else {
                throw ToolCallGateError.duplicateCallID
            }
            guard let definition = definitionsByName[call.name] else {
                throw ToolValidationError.unknownTool
            }

            try validator.validate(call, against: definition)
            let fingerprint = try Self.fingerprint(call)
            guard seenFingerprints.insert(fingerprint).inserted else {
                throw ToolCallGateError.repeatedCall
            }

            let approval: ToolApprovalRequirement
            switch definition.capability {
            case .readOnly:
                approval = .none
            case .externalSideEffect, .destructive:
                approval = .userConfirmation
            }
            prepared.append(
                PreparedToolCall(
                    call: call,
                    capability: definition.capability,
                    approvalRequirement: approval
                )
            )
        }

        return prepared
    }

    private static func fingerprint(_ call: ToolCall) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let arguments = try encoder.encode(call.arguments)
        return call.name + ":" + arguments.base64EncodedString()
    }
}
