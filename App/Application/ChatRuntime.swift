import Foundation

/// Coordinates bounded inference and sequential tool-execution rounds for each conversation.
/// Provider and engine SDK details remain behind the InferenceEngine contract.
final class ChatRuntime: SendMessageUseCase, @unchecked Sendable {
    private let engine: any InferenceEngine
    private let conversations: any ConversationRepository
    private let resources: any ResourceMonitoring
    private let policy: ChatRuntimePolicy
    private let sleeper: any RuntimeSleeper
    private let retrySleeper: any RuntimeSleeper
    private let registeredTools: [ToolDefinition]
    private let toolUseEnabled: Bool
    private let toolExecutor: (any ToolExecuting)?
    private let requestApproval: @Sendable (PreparedToolCall) async -> Bool
    private let toolOrchestrator = ToolOrchestrator()
    private let lock = NSLock()

    static let maximumToolRounds = 4
    static let maximumToolCallsPerRequest = 16

    private struct InferenceRoundResult {
        let text: String
        let toolCalls: [ToolCall]
        let finishReason: InferenceFinishReason
    }
    private var activeTasks: [UUID: (requestID: UUID, task: Task<Void, Never>)] = [:]
    private var terminationReasons: [UUID: TerminationReason] = [:]

    private enum TerminationReason: Equatable {
        case cancelled
        case deadline
        case thermalPressure
    }

    init(
        engine: any InferenceEngine,
        conversations: any ConversationRepository,
        resources: any ResourceMonitoring,
        policy: ChatRuntimePolicy = ChatRuntimePolicy(),
        sleeper: any RuntimeSleeper = ContinuousRuntimeSleeper(),
        retrySleeper: any RuntimeSleeper = ContinuousRuntimeSleeper(),
        registeredTools: [ToolDefinition] = [],
        toolUseEnabled: Bool = false,
        toolExecutor: (any ToolExecuting)? = nil,
        requestApproval: @escaping @Sendable (PreparedToolCall) async -> Bool = { _ in false }
    ) {
        self.engine = engine
        self.conversations = conversations
        self.resources = resources
        self.policy = policy
        self.sleeper = sleeper
        self.retrySleeper = retrySleeper
        self.registeredTools = registeredTools
        self.toolUseEnabled = toolUseEnabled && toolExecutor != nil && !registeredTools.isEmpty
        self.toolExecutor = toolExecutor
        self.requestApproval = requestApproval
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

            let cancelBeforeRegistration = lock.withLock {
                guard activeTasks[command.conversationID]?.requestID == requestID,
                      terminationReasons[requestID] == nil else {
                    return true
                }
                activeTasks[command.conversationID] = (requestID, task)
                return false
            }
            if cancelBeforeRegistration {
                task.cancel()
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
        var thermalWatchTask: Task<Void, Never>?
        defer { thermalWatchTask?.cancel() }

        do {
            try Task.checkCancellation()
            let resourceSnapshot = await resources.snapshot()
            let workload: ResourceWorkload
            switch command.model {
            case .local:
                workload = .localInference
            case .remote:
                workload = .remoteInference
            }
            guard ResourceThermalPolicy.allowsNewInference(
                workload: workload,
                condition: resourceSnapshot.thermalCondition
            ) else {
                throw ChatApplicationError.resourcesUnavailable
            }

            if case .local(let model) = command.model {
                // Consume the stream's initial state before persisting or starting
                // inference. A background watcher alone can lose a buffered
                // critical event when a fast engine completes before it is scheduled.
                let thermalReader = ThermalStateChangeReader(
                    stream: resources.thermalStateChanges()
                )
                if let initialCondition = await thermalReader.next(),
                   ResourceThermalPolicy.shouldCancelActiveLocalInference(
                       condition: initialCondition
                   ) {
                    throw ChatApplicationError.resourcesUnavailable
                }

                thermalWatchTask = Task { [weak self, thermalReader] in
                    while let condition = await thermalReader.next() {
                        guard ResourceThermalPolicy.shouldCancelActiveLocalInference(
                            condition: condition
                        ) else { continue }
                        self?.terminate(
                            conversationID: command.conversationID,
                            requestID: requestID,
                            reason: .thermalPressure
                        )
                        return
                    }
                }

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

            conversation.append(ConversationMessage(role: .user, content: command.prompt, attachments: command.attachments))

            var inferenceMessages = conversation.messages.map {
                InferenceMessage(role: $0.role, content: $0.content, attachments: $0.attachments)
            }

            // Validate the initial request before committing the user's message.
            let initialRequest = InferenceRequest(
                conversationID: command.conversationID,
                model: command.model,
                messages: inferenceMessages,
                configuration: command.configuration,
                tools: toolUseEnabled ? registeredTools : [],
                modalityCapabilities: command.modalityCapabilities
            )
            guard initialRequest.validationError == nil else {
                throw ChatApplicationError.invalidCommand(
                    initialRequest.validationError ?? "Invalid inference request."
                )
            }

            do {
                try await conversations.save(conversation)
            } catch {
                throw ChatApplicationError.persistenceFailed
            }

            var response = ""
            var toolRound = 0
            var totalToolCalls = 0
            var seenToolCallFingerprints = Set<String>()

            while true {
                try Task.checkCancellation()
                let request = InferenceRequest(
                    conversationID: command.conversationID,
                    model: command.model,
                    messages: inferenceMessages,
                    configuration: command.configuration,
                    tools: toolUseEnabled ? registeredTools : [],
                    modalityCapabilities: command.modalityCapabilities
                )
                guard request.validationError == nil else {
                    throw ChatApplicationError.inferenceFailed
                }

                let round = try await collectInferenceResponse(
                    for: request,
                    continuation: continuation
                )
                guard response.utf8.count + round.text.utf8.count <= ConversationMessage.maximumContentBytes else {
                    throw ChatApplicationError.inferenceFailed
                }
                response.append(round.text)

                guard round.finishReason != .length else {
                    throw ChatApplicationError.responseTruncated
                }

                guard !round.toolCalls.isEmpty else {
                    guard round.finishReason != .toolCalls else {
                        throw ChatApplicationError.toolExecutionFailed
                    }
                    break
                }

                guard round.finishReason == .toolCalls,
                      toolUseEnabled,
                      let toolExecutor,
                      toolRound < Self.maximumToolRounds else {
                    throw ChatApplicationError.toolExecutionFailed
                }

                totalToolCalls += round.toolCalls.count
                guard totalToolCalls <= Self.maximumToolCallsPerRequest else {
                    throw ChatApplicationError.toolExecutionFailed
                }

                inferenceMessages.append(
                    InferenceMessage(
                        role: .assistant,
                        content: round.text,
                        toolCalls: round.toolCalls
                    )
                )

                for call in round.toolCalls {
                    let fingerprint = try ToolCallGate.fingerprint(call)
                    guard seenToolCallFingerprints.insert(fingerprint).inserted else {
                        throw ChatApplicationError.toolExecutionFailed
                    }
                }

                let results = try await toolOrchestrator.execute(
                    round.toolCalls,
                    registeredTools: registeredTools,
                    toolUseEnabled: toolUseEnabled,
                    executor: toolExecutor,
                    timeout: policy.toolExecutionTimeout,
                    requestApproval: { [requestApproval] prepared in
                        if prepared.approvalRequirement == .userConfirmation {
                            continuation.yield(.toolApprovalRequired(prepared.call))
                        }
                        return await requestApproval(prepared)
                    }
                )

                for result in results {
                    inferenceMessages.append(
                        InferenceMessage(
                            role: .tool,
                            content: result.modelContextContent,
                            toolCallID: result.callID
                        )
                    )
                }
                toolRound += 1
            }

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
    ) async throws -> InferenceRoundResult {
        var retryAttempt = 0

        while true {
            var response = ""
            var toolCalls: [ToolCall] = []
            var emittedEvent = false
            var completionReason: InferenceFinishReason?

            do {
                for try await event in engine.stream(for: request) {
                    try Task.checkCancellation()
                    guard completionReason == nil else {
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
                    case .toolCall(let call):
                        guard toolCalls.count < ToolCallGate.maximumCallsPerResponse else {
                            throw ChatApplicationError.toolExecutionFailed
                        }
                        toolCalls.append(call)
                        emittedEvent = true
                    case .completed(let reason):
                        completionReason = reason
                    }
                }

                guard let completionReason else {
                    throw ChatApplicationError.inferenceFailed
                }
                guard toolCalls.isEmpty == (completionReason != .toolCalls) else {
                    throw ChatApplicationError.toolExecutionFailed
                }
                return InferenceRoundResult(
                    text: response,
                    toolCalls: toolCalls,
                    finishReason: completionReason
                )
            } catch {
                guard !emittedEvent,
                      completionReason == nil,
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
        case .authenticationRequired, .invalidResponse, .modelNotFound,
             .contextWindowExceeded, .unsupportedRequest:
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
        case .thermalPressure:
            return ChatApplicationError.resourcesUnavailable
        case nil:
            break
        }
        if error is CancellationError {
            return CancellationError()
        }
        if let applicationError = error as? ChatApplicationError {
            return applicationError
        }
        if let toolError = error as? ToolOrchestratorError, toolError == .timedOut {
            return ChatApplicationError.toolTimedOut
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
            case .contextWindowExceeded:
                return ChatApplicationError.contextWindowExceeded
            case .unsupportedRequest:
                return ChatApplicationError.unsupportedInferenceRequest
            }
        }
        // Unclassified provider SDK and URLSession errors never cross this boundary.
        return ChatApplicationError.inferenceFailed
    }
}


/// Serializes access to the single-consumer thermal transition stream.
private actor ThermalStateChangeReader {
    private var iterator: AsyncStream<ResourceThermalCondition>.Iterator

    init(stream: AsyncStream<ResourceThermalCondition>) {
        iterator = stream.makeAsyncIterator()
    }

    func next() async -> ResourceThermalCondition? {
        // AsyncStream.Iterator.next() mutates its iterator across suspension.
        // Copy it into a local value, await, then restore actor-isolated state.
        var currentIterator = iterator
        let value = await currentIterator.next()
        iterator = currentIterator
        return value
    }
}
