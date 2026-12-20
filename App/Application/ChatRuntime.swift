import Foundation

/// Coordinates one bounded inference request for each conversation.
/// Provider and engine SDK details remain behind the InferenceEngine contract.
final class ChatRuntime: SendMessageUseCase, @unchecked Sendable {
    private let engine: any InferenceEngine
    private let conversations: any ConversationRepository
    private let resources: any ResourceMonitoring
    private let policy: ChatRuntimePolicy
    private let sleeper: any RuntimeSleeper
    private let retrySleeper: any RuntimeSleeper
    private let lock = NSLock()
    private var activeTasks: [UUID: (requestID: UUID, task: Task<Void, Never>)] = [:]
    private var terminationReasons: [UUID: TerminationReason] = [:]

    private enum TerminationReason: Equatable {
        case cancelled
        case deadline
    }

    init(
        engine: any InferenceEngine,
        conversations: any ConversationRepository,
        resources: any ResourceMonitoring,
        policy: ChatRuntimePolicy = ChatRuntimePolicy(),
        sleeper: any RuntimeSleeper = ContinuousRuntimeSleeper(),
        retrySleeper: any RuntimeSleeper = ContinuousRuntimeSleeper()
    ) {
        self.engine = engine
        self.conversations = conversations
        self.resources = resources
        self.policy = policy
        self.sleeper = sleeper
        self.retrySleeper = retrySleeper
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
                let deadlineTask = Task { [weak self] in
                    guard let self else { return }
                    do {
                        try await self.sleeper.sleep(for: self.policy.requestTimeout)
                    } catch {
                        return
                    }
                    self.terminate(
                        conversationID: command.conversationID,
                        requestID: requestID,
                        reason: .deadline
                    )
                }
                defer {
                    deadlineTask.cancel()
                    self.release(conversationID: command.conversationID, requestID: requestID)
                }
                await self.execute(command, requestID: requestID, continuation: continuation)
            }

            lock.withLock {
                guard activeTasks[command.conversationID]?.requestID == requestID else {
                    task.cancel()
                    return
                }
                activeTasks[command.conversationID] = (requestID, task)
            }

            continuation.onTermination = { @Sendable [weak self] _ in
                self?.terminate(
                    conversationID: command.conversationID,
                    requestID: requestID,
                    reason: .cancelled
                )
            }
        }
    }

    func cancel(conversationID: UUID) async {
        let requestID = lock.withLock { activeTasks[conversationID]?.requestID }
        guard let requestID else { return }
        terminate(conversationID: conversationID, requestID: requestID, reason: .cancelled)
    }

    private func terminate(
        conversationID: UUID,
        requestID: UUID,
        reason: TerminationReason
    ) {
        let task = lock.withLock { () -> Task<Void, Never>? in
            guard activeTasks[conversationID]?.requestID == requestID,
                  terminationReasons[requestID] == nil else { return nil }
            terminationReasons[requestID] = reason
            return activeTasks[conversationID]?.task
        }
        task?.cancel()
    }

    private func terminationReason(for requestID: UUID) -> TerminationReason? {
        lock.withLock { terminationReasons[requestID] }
    }

    private func release(conversationID: UUID, requestID: UUID) {
        lock.withLock {
            guard activeTasks[conversationID]?.requestID == requestID else { return }
            activeTasks.removeValue(forKey: conversationID)
            terminationReasons.removeValue(forKey: requestID)
        }
    }

    private func execute(
        _ command: SendMessageCommand,
        requestID: UUID,
        continuation: AsyncThrowingStream<ChatEvent, Error>.Continuation
    ) async {
        do {
            try Task.checkCancellation()
            let resourceSnapshot = await resources.snapshot()
            guard resourceSnapshot.thermalCondition != .critical else {
                throw ChatApplicationError.resourcesUnavailable
            }

            if case .local(let model) = command.model {
                let assessment = ModelResourceAssessment.evaluateInference(
                    runtimeProfile: model.runtimeProfile,
                    availableAppMemoryBytes: resourceSnapshot.availableMemoryBytes
                )
                guard assessment.canAttemptInference else {
                    throw ChatApplicationError.resourcesUnavailable
                }
            }

            var conversation: Conversation
            do {
                conversation = try await conversations.conversation(id: command.conversationID)
                    ?? Conversation(id: command.conversationID)
            } catch {
                throw ChatApplicationError.persistenceFailed
            }

            conversation.append(ConversationMessage(role: .user, content: command.prompt))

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

            // Validate the complete inference request before committing the user's
            // message, so rejected requests cannot leave orphaned history entries.
            do {
                try await conversations.save(conversation)
            } catch {
                throw ChatApplicationError.persistenceFailed
            }

            let response = try await collectInferenceResponse(
                for: request,
                continuation: continuation
            )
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
        } catch {
            continuation.finish(throwing: normalizedError(error, requestID: requestID))
        }
    }

    private func collectInferenceResponse(
        for request: InferenceRequest,
        continuation: AsyncThrowingStream<ChatEvent, Error>.Continuation
    ) async throws -> String {
        var retryAttempt = 0

        while true {
            var response = ""
            var emittedEvent = false
            var receivedCompletion = false

            do {
                for try await event in engine.stream(for: request) {
                    try Task.checkCancellation()
                    guard !receivedCompletion else {
                        throw ChatApplicationError.inferenceFailed
                    }

                    switch event {
                    case .textDelta(let delta):
                        guard response.utf8.count + delta.utf8.count <= ConversationMessage.maximumContentBytes else {
                            throw ChatApplicationError.inferenceFailed
                        }
                        response.append(delta)
                        emittedEvent = true
                        continuation.yield(.textDelta(delta))
                    case .usage(let usage):
                        guard usage.isValid else { throw ChatApplicationError.inferenceFailed }
                        emittedEvent = true
                        continuation.yield(.usage(usage))
                    case .toolCall:
                        // Tool execution and approval are deliberately implemented in the
                        // dedicated tools/runtime stage; never execute an unapproved call.
                        throw ChatApplicationError.toolExecutionFailed
                    case .completed:
                        receivedCompletion = true
                    }
                }

                guard receivedCompletion else { throw ChatApplicationError.inferenceFailed }
                return response
            } catch {
                guard !emittedEvent,
                      !receivedCompletion,
                      retryAttempt < policy.maximumRetryAttempts,
                      let delay = retryDelay(for: error) else {
                    throw error
                }

                try await retrySleeper.sleep(for: delay)
                try Task.checkCancellation()
                retryAttempt += 1
            }
        }
    }

    /// Retries only transient failures, and only before any event reached the caller.
    private func retryDelay(for error: Error) -> Duration? {
        guard let engineError = error as? InferenceEngineError else { return nil }
        switch engineError {
        case .networkUnavailable:
            return policy.fallbackRetryDelay
        case .serviceUnavailable(let retryAfter):
            return retryAfter.map { .seconds($0.seconds) } ?? policy.fallbackRetryDelay
        case .rateLimited(let retryAfter):
            guard let retryAfter else { return nil }
            return .seconds(retryAfter.seconds)
        case .authenticationRequired, .invalidResponse, .modelNotFound, .unsupportedRequest:
            return nil
        }
    }

    private func normalizedError(_ error: Error, requestID: UUID) -> Error {
        // Deadline is the terminal cause even if an adapter surfaces a
        // transport-specific cancellation error while unwinding.
        switch terminationReason(for: requestID) {
        case .deadline:
            return ChatApplicationError.deadlineExceeded
        case .cancelled:
            return CancellationError()
        case nil:
            break
        }
        if error is CancellationError {
            return CancellationError()
        }
        if let applicationError = error as? ChatApplicationError {
            return applicationError
        }
        if let engineError = error as? InferenceEngineError {
            switch engineError {
            case .authenticationRequired:
                return ChatApplicationError.authenticationRequired
            case .rateLimited(let retryAfter):
                return ChatApplicationError.rateLimited(retryAfterSeconds: retryAfter?.seconds)
            case .networkUnavailable:
                return ChatApplicationError.networkUnavailable
            case .serviceUnavailable(let retryAfter):
                return ChatApplicationError.providerUnavailable(retryAfterSeconds: retryAfter?.seconds)
            case .invalidResponse:
                return ChatApplicationError.invalidProviderResponse
            case .modelNotFound:
                return ChatApplicationError.modelUnavailable
            case .unsupportedRequest:
                return ChatApplicationError.unsupportedInferenceRequest
            }
        }
        // Unclassified provider SDK and URLSession errors never cross this boundary.
        return ChatApplicationError.inferenceFailed
    }
}
