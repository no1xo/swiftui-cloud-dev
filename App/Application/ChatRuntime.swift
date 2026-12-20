import Foundation

/// Coordinates one bounded inference request for each conversation.
/// Provider and engine SDK details remain behind the InferenceEngine contract.
final class ChatRuntime: SendMessageUseCase, @unchecked Sendable {
    private let engine: any InferenceEngine
    private let conversations: any ConversationRepository
    private let resources: any ResourceMonitoring
    private let lock = NSLock()
    private var activeTasks: [UUID: (requestID: UUID, task: Task<Void, Never>)] = [:]

    init(
        engine: any InferenceEngine,
        conversations: any ConversationRepository,
        resources: any ResourceMonitoring
    ) {
        self.engine = engine
        self.conversations = conversations
        self.resources = resources
    }

    func send(_ command: SendMessageCommand) -> AsyncThrowingStream<ChatEvent, Error> {
        AsyncThrowingStream { continuation in
            guard command.validationError == nil else {
                continuation.finish(throwing: ChatApplicationError.invalidCommand(
                    command.validationError ?? "Invalid command."
                ))
                return
            }

            let requestID = UUID()
            let reserved = lock.withLock { () -> Bool in
                guard activeTasks[command.conversationID] == nil else { return false }
                // A placeholder prevents a second request from racing task creation.
                activeTasks[command.conversationID] = (requestID, Task {})
                return true
            }

            guard reserved else {
                continuation.finish(throwing: ChatApplicationError.requestAlreadyRunning)
                return
            }

            let task = Task { [weak self] in
                guard let self else {
                    continuation.finish(throwing: CancellationError())
                    return
                }
                defer { self.release(conversationID: command.conversationID, requestID: requestID) }
                await self.execute(command, continuation: continuation)
            }

            lock.withLock {
                guard activeTasks[command.conversationID]?.requestID == requestID else {
                    task.cancel()
                    return
                }
                activeTasks[command.conversationID] = (requestID, task)
            }

            continuation.onTermination = { @Sendable _ in task.cancel() }
        }
    }

    func cancel(conversationID: UUID) async {
        let task = lock.withLock { activeTasks[conversationID]?.task }
        task?.cancel()
    }

    private func release(conversationID: UUID, requestID: UUID) {
        lock.withLock {
            guard activeTasks[conversationID]?.requestID == requestID else { return }
            activeTasks.removeValue(forKey: conversationID)
        }
    }

    private func execute(
        _ command: SendMessageCommand,
        continuation: AsyncThrowingStream<ChatEvent, Error>.Continuation
    ) async {
        do {
            try Task.checkCancellation()
            let resourceSnapshot = await resources.snapshot()
            guard resourceSnapshot.thermalCondition != .critical else {
                throw ChatApplicationError.resourcesUnavailable
            }

            var conversation: Conversation
            do {
                conversation = try await conversations.conversation(id: command.conversationID)
                    ?? Conversation(id: command.conversationID)
            } catch {
                throw ChatApplicationError.persistenceFailed
            }

            conversation.append(ConversationMessage(role: .user, content: command.prompt))
            do {
                try await conversations.save(conversation)
            } catch {
                throw ChatApplicationError.persistenceFailed
            }

            let request = InferenceRequest(
                conversationID: command.conversationID,
                model: command.model,
                messages: conversation.messages.map {
                    InferenceMessage(role: $0.role, content: $0.content)
                },
                configuration: command.configuration
            )
            guard request.validationError == nil else {
                throw ChatApplicationError.invalidCommand(
                    request.validationError ?? "Invalid inference request."
                )
            }

            var response = ""
            var receivedCompletion = false
            for try await event in engine.stream(for: request) {
                try Task.checkCancellation()
                guard !receivedCompletion else { throw ChatApplicationError.inferenceFailed }
                switch event {
                case .textDelta(let delta):
                    guard response.utf8.count + delta.utf8.count <= ConversationMessage.maximumContentBytes else {
                        throw ChatApplicationError.inferenceFailed
                    }
                    response.append(delta)
                    continuation.yield(.textDelta(delta))
                case .usage(let usage):
                    guard usage.isValid else { throw ChatApplicationError.inferenceFailed }
                    continuation.yield(.usage(usage))
                case .toolCall:
                    // Tool execution and approval are deliberately implemented in the
                    // dedicated tools/runtime stage; never execute an unapproved call.
                    throw ChatApplicationError.toolExecutionFailed
                case .completed:
                    guard !receivedCompletion else { throw ChatApplicationError.inferenceFailed }
                    receivedCompletion = true
                }
            }

            guard receivedCompletion else { throw ChatApplicationError.inferenceFailed }
            try Task.checkCancellation()
            let assistantMessage = ConversationMessage(role: .assistant, content: response)
            conversation.append(assistantMessage)
            do {
                try await conversations.save(conversation)
            } catch {
                throw ChatApplicationError.persistenceFailed
            }
            continuation.yield(.completed(assistantMessage))
            continuation.finish()
        } catch is CancellationError {
            continuation.finish(throwing: CancellationError())
        } catch let error as ChatApplicationError {
            continuation.finish(throwing: error)
        } catch {
            continuation.finish(throwing: ChatApplicationError.inferenceFailed)
        }
    }
}
