import XCTest
@testable import SwiftUICloudDev

final class ChatRuntimeTests: XCTestCase {
    func testCompositionRootStreamsAndPersistsDeterministicConversation() async throws {
        let conversationID = UUID()
        let repository = InMemoryConversationRepository()
        let engine = DeterministicInferenceEngine(events: [
            .textDelta("A deterministic "),
            .textDelta("answer."),
            .usage(InferenceUsage(inputTokens: 3, outputTokens: 4)),
            .completed(.stop)
        ])
        let dependencies = AppCompositionRoot.makeDependencies(
            engine: engine,
            conversations: repository,
            resources: FixedResourceMonitor(condition: .nominal)
        )
        let command = validCommand(conversationID: conversationID)

        var received: [ChatEvent] = []
        for try await event in dependencies.sendMessage.send(command) {
            received.append(event)
        }

        XCTAssertEqual(received.count, 4)
        XCTAssertEqual(received[0], .textDelta("A deterministic "))
        XCTAssertEqual(received[1], .textDelta("answer."))
        XCTAssertEqual(received[2], .usage(InferenceUsage(inputTokens: 3, outputTokens: 4)))
        guard case .completed(let completedMessage) = received[3] else {
            return XCTFail("Expected a completed assistant message.")
        }
        XCTAssertEqual(completedMessage.content, "A deterministic answer.")

        let stored = try await repository.conversation(id: conversationID)
        XCTAssertEqual(stored?.messages.map(\.role), [.user, .assistant])
        XCTAssertEqual(stored?.messages.map(\.content), [
            "What is dependency injection?",
            "A deterministic answer."
        ])
    }

    func testRuntimePassesCompleteSQLiteConversationHistoryWithoutMessageCountCap() async throws {
        let conversationID = UUID()
        let databaseDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ChatRuntimeSQLiteHistoryTests", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let databaseURL = databaseDirectory.appendingPathComponent("conversations.sqlite")
        defer { try? FileManager.default.removeItem(at: databaseDirectory) }
        let repository = SQLiteConversationRepository(databaseURL: databaseURL)
        let existingMessages = (0..<300).map { index in
            ConversationMessage(
                role: index.isMultiple(of: 2) ? .user : .assistant,
                content: "Historical message \(index)"
            )
        }
        try await repository.save(
            Conversation(id: conversationID, messages: existingMessages)
        )

        let engine = HistoryCapturingInferenceEngine()
        let runtime = ChatRuntime(
            engine: engine,
            conversations: repository,
            resources: FixedResourceMonitor(condition: .nominal)
        )

        for try await _ in runtime.send(validCommand(conversationID: conversationID)) {}

        XCTAssertEqual(engine.capturedMessages?.count, 301)
        XCTAssertEqual(engine.capturedMessages?.first?.content, "Historical message 0")
        XCTAssertEqual(engine.capturedMessages?.last?.content, "What is dependency injection?")

        let stored = try await repository.conversation(id: conversationID)
        XCTAssertEqual(stored?.messages.count, 302)
    }

    func testRuntimePersistsAndForwardsValidatedImageAttachments() async throws {
        let conversationID = UUID()
        let repository = InMemoryConversationRepository()
        let attachment = ChatAttachment(
            fileName: "runtime-image.png",
            mimeType: "image/png",
            kind: .image,
            data: Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        )
        let engine = HistoryCapturingInferenceEngine()
        let runtime = ChatRuntime(
            engine: engine,
            conversations: repository,
            resources: FixedResourceMonitor(condition: .nominal)
        )
        let command = SendMessageCommand(
            conversationID: conversationID,
            prompt: "Describe the image.",
            model: .remote(connectionID: UUID(), provider: .openAI, modelID: "vision-model"),
            configuration: .defaults,
            attachments: [attachment],
            modalityCapabilities: ModelModalityCapabilities(
                images: .supported,
                videos: .unknown,
                documents: .unknown
            )
        )

        for try await _ in runtime.send(command) {}

        let stored = try await repository.conversation(id: conversationID)
        XCTAssertEqual(stored?.messages.first?.attachments, [attachment])
        XCTAssertEqual(engine.capturedMessages?.last?.attachments, [attachment])
    }

    func testRuntimeDoesNotPersistAssistantWhenEngineOmitsCompletion() async throws {
        let conversationID = UUID()
        let repository = InMemoryConversationRepository()
        let dependencies = AppCompositionRoot.makeDependencies(
            engine: DeterministicInferenceEngine(events: [.textDelta("partial")]),
            conversations: repository,
            resources: FixedResourceMonitor(condition: .nominal)
        )

        do {
            for try await _ in dependencies.sendMessage.send(validCommand(conversationID: conversationID)) {}
            XCTFail("Expected an incomplete inference stream to fail.")
        } catch let error as ChatApplicationError {
            XCTAssertEqual(error, .inferenceFailed)
        }

        let stored = try await repository.conversation(id: conversationID)
        XCTAssertEqual(stored?.messages.map(\.role), [.user])
    }

    func testCriticalThermalTransitionCancelsActiveLocalInference() async throws {
        let conversationID = UUID()
        let engine = BlockingInferenceEngine()
        let resources = MutableThermalResourceMonitor()
        // Establish the stream's initial state before starting local inference.
        resources.send(.nominal)
        let profile = ModelRuntimeProfile(
            weightsBytes: 1_000,
            keyValueCacheBytes: 200,
            computeBufferBytes: 100,
            runtimeOverheadBytes: 100
        )
        let command = SendMessageCommand(
            conversationID: conversationID,
            prompt: "Run local inference",
            model: .local(ModelDescriptor(
                displayName: "Profiled model",
                format: .gguf,
                localPath: "/models/profiled.gguf",
                runtimeProfile: profile
            )),
            configuration: .defaults
        )
        let runtime = ChatRuntime(
            engine: engine,
            conversations: InMemoryConversationRepository(),
            resources: resources
        )
        let consumer = Task<ChatApplicationError?, Never> {
            do {
                for try await _ in runtime.send(command) {}
                return nil
            } catch let error as ChatApplicationError {
                return error
            } catch {
                return nil
            }
        }

        await fulfillment(of: [engine.started], timeout: 2)
        resources.send(.critical)
        await fulfillment(of: [engine.terminated], timeout: 2)

        let result = await consumer.value
        XCTAssertEqual(result, .resourcesUnavailable)
    }

    func testBufferedCriticalThermalEventCancelsLocalInferenceAfterSnapshot() async throws {
        let conversationID = UUID()
        let repository = InMemoryConversationRepository()
        let engine = DeterministicInferenceEngine(events: [
            .textDelta("This response must not complete."),
            .completed(.stop)
        ])
        let resources = MutableThermalResourceMonitor()
        // The point-in-time snapshot remains nominal, but a critical transition
        // arrives before the runtime subscribes to the thermal event stream.
        resources.send(.critical)
        let runtime = ChatRuntime(
            engine: engine,
            conversations: repository,
            resources: resources
        )
        let profile = ModelRuntimeProfile(
            weightsBytes: 1_000,
            keyValueCacheBytes: 200,
            computeBufferBytes: 100,
            runtimeOverheadBytes: 100
        )
        let command = SendMessageCommand(
            conversationID: conversationID,
            prompt: "Run local inference",
            model: .local(ModelDescriptor(
                displayName: "Profiled model",
                format: .gguf,
                localPath: "/models/profiled.gguf",
                runtimeProfile: profile
            )),
            configuration: .defaults
        )
        let finished = expectation(description: "Local request terminates on buffered critical pressure.")
        let consumer = Task<ChatApplicationError?, Never> {
            defer { finished.fulfill() }
            do {
                for try await _ in runtime.send(command) {}
                return nil
            } catch let error as ChatApplicationError {
                return error
            } catch {
                return nil
            }
        }

        await fulfillment(of: [finished], timeout: 2)
        let result = await consumer.value
        XCTAssertEqual(result, .resourcesUnavailable)
        let storedConversation = try await repository.conversation(id: conversationID)
        XCTAssertFalse(storedConversation?.messages.contains(where: { $0.role == .assistant }) ?? false)
    }

    func testRuntimeAllowsRemoteInferenceWhenDeviceThermalConditionIsCritical() async throws {
        let conversationID = UUID()
        let repository = InMemoryConversationRepository()
        let dependencies = AppCompositionRoot.makeDependencies(
            engine: DeterministicInferenceEngine(events: [
                .textDelta("Remote inference remains available."),
                .completed(.stop)
            ]),
            conversations: repository,
            resources: FixedResourceMonitor(condition: .critical)
        )

        var received: [ChatEvent] = []
        for try await event in dependencies.sendMessage.send(validCommand(conversationID: conversationID)) {
            received.append(event)
        }

        guard case .completed(let message)? = received.last else {
            return XCTFail("Expected remote inference to complete.")
        }
        XCTAssertEqual(message.content, "Remote inference remains available.")
        let stored = try await repository.conversation(id: conversationID)
        XCTAssertEqual(stored?.messages.map(\.role), [.user, .assistant])
    }

    func testRuntimeExecutesApprovedToolAndContinuesInferenceWithToolResult() async throws {
        let conversationID = UUID()
        let repository = InMemoryConversationRepository()
        let definition = ToolDefinition(
            name: "lookup",
            description: "Looks up a test value.",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "query": .object(["type": .string("string")])
                ]),
                "required": .array([.string("query")]),
                "additionalProperties": .bool(false)
            ]),
            capability: .externalSideEffect
        )
        let call = ToolCall(
            callID: "call-1",
            name: "lookup",
            arguments: .object(["query": .string("swift")])
        )
        let engine = RetrySequenceInferenceEngine(outcomes: [
            .events([.toolCall(call), .completed(.toolCalls)]),
            .events([.textDelta("The lookup result was processed."), .completed(.stop)])
        ])
        let executor = RecordingRuntimeToolExecutor()
        let approval = RuntimeToolApprovalRecorder()
        let runtime = ChatRuntime(
            engine: engine,
            conversations: repository,
            resources: FixedResourceMonitor(condition: .nominal),
            registeredTools: [definition],
            toolUseEnabled: true,
            toolExecutor: executor,
            requestApproval: { prepared in await approval.approve(prepared) }
        )

        var received: [ChatEvent] = []
        for try await event in runtime.send(validCommand(conversationID: conversationID)) {
            received.append(event)
        }

        XCTAssertEqual(received.first, .toolApprovalRequired(call))
        guard case .completed(let assistantMessage)? = received.last else {
            return XCTFail("Expected the assistant to continue and complete after tool execution.")
        }
        XCTAssertEqual(assistantMessage.content, "The lookup result was processed.")

        let approvalRequests = await approval.recordedRequests()
        XCTAssertEqual(approvalRequests.count, 1)
        XCTAssertEqual(approvalRequests.first?.call, call)
        XCTAssertEqual(approvalRequests.first?.approvalRequirement, .userConfirmation)

        let executedCalls = await executor.recordedCalls()
        XCTAssertEqual(executedCalls, [call])

        let requests = engine.capturedRequests
        XCTAssertEqual(requests.count, 2)
        let continuationMessages = requests[1].messages
        XCTAssertEqual(continuationMessages.suffix(2).map(\.role), [.assistant, .tool])
        XCTAssertEqual(continuationMessages.last?.toolCallID, call.callID)
        XCTAssertEqual(
            continuationMessages.last?.content,
            ToolResult(callID: call.callID, content: "lookup-result", isError: false).modelContextContent
        )

        let stored = try await repository.conversation(id: conversationID)
        XCTAssertEqual(stored?.messages.map(\.role), [.user, .assistant])
        XCTAssertEqual(stored?.messages.last?.content, assistantMessage.content)
    }

    func testRuntimeExecutesReadOnlyWebSearchWithoutApprovalAndContinuesInference() async throws {
        let conversationID = UUID()
        let repository = InMemoryConversationRepository()
        let definition = WebSearchToolContract.definition
        let call = ToolCall(
            callID: "web-search-call-1",
            name: definition.name,
            arguments: .object(["query": .string("Swift concurrency")])
        )
        let engine = RetrySequenceInferenceEngine(outcomes: [
            .events([.toolCall(call), .completed(.toolCalls)]),
            .events([.textDelta("Search result summarized."), .completed(.stop)])
        ])
        let executor = RecordingRuntimeToolExecutor()
        let approval = RuntimeToolApprovalRecorder()
        let runtime = ChatRuntime(
            engine: engine,
            conversations: repository,
            resources: FixedResourceMonitor(condition: .nominal),
            registeredTools: [definition],
            toolUseEnabled: true,
            toolExecutor: executor,
            requestApproval: { prepared in await approval.approve(prepared) }
        )

        var received: [ChatEvent] = []
        for try await event in runtime.send(validCommand(conversationID: conversationID)) {
            received.append(event)
        }

        XCTAssertFalse(received.contains(.toolApprovalRequired(call)))
        guard case .completed(let completedMessage)? = received.last else {
            return XCTFail("Expected inference to continue after read-only web search.")
        }
        XCTAssertEqual(completedMessage.content, "Search result summarized.")
        let approvalRequests = await approval.recordedRequests()
        let executedCalls = await executor.recordedCalls()
        XCTAssertTrue(approvalRequests.isEmpty)
        XCTAssertEqual(executedCalls, [call])

        let requests = engine.capturedRequests
        XCTAssertEqual(requests.count, 2)
        XCTAssertEqual(requests[0].tools, [definition])
        let continuationMessages = requests[1].messages
        XCTAssertEqual(continuationMessages.suffix(2).map(\.role), [.assistant, .tool])
        XCTAssertEqual(continuationMessages.last?.toolCallID, call.callID)
        XCTAssertEqual(
            continuationMessages.last?.content,
            ToolResult(callID: call.callID, content: "lookup-result", isError: false).modelContextContent
        )
    }

    func testRuntimeAllowsOnlyOneOfSimultaneousRequestsForSameConversation() async throws {
        let conversationID = UUID()
        let participantCount = 8
        let engine = BlockingInferenceEngine()
        let runtime = ChatRuntime(
            engine: engine,
            conversations: InMemoryConversationRepository(),
            resources: FixedResourceMonitor(condition: .nominal)
        )
        let barrier = RuntimeStartBarrier(participantCount: participantCount)
        let consumers = (0..<participantCount).map { _ in
            Task<Bool, Never> {
                await barrier.wait()
                do {
                    for try await _ in runtime.send(validCommand(conversationID: conversationID)) {}
                    return true
                } catch let error as ChatApplicationError {
                    return error != .requestAlreadyRunning
                } catch {
                    // The single accepted request is cancelled after the race is observed.
                    return true
                }
            }
        }

        await fulfillment(of: [engine.started], timeout: 2)
        await runtime.cancel(conversationID: conversationID)
        await fulfillment(of: [engine.terminated], timeout: 2)

        var acceptedCount = 0
        for consumer in consumers {
            if await consumer.value {
                acceptedCount += 1
            }
        }
        XCTAssertEqual(acceptedCount, 1, "Exactly one concurrent request may own a conversation.")
    }

    func testCancellingRuntimeRequestTerminatesInferenceStream() async throws {
        let conversationID = UUID()
        let engine = BlockingInferenceEngine()
        let runtime = ChatRuntime(
            engine: engine,
            conversations: InMemoryConversationRepository(),
            resources: FixedResourceMonitor(condition: .nominal)
        )
        let consumer = Task<Bool, Never> {
            do {
                for try await _ in runtime.send(validCommand(conversationID: conversationID)) {}
                return false
            } catch {
                return error is CancellationError
            }
        }

        await fulfillment(of: [engine.started], timeout: 2)
        await runtime.cancel(conversationID: conversationID)
        await fulfillment(of: [engine.terminated], timeout: 2)
        let wasCancelled = await consumer.value
        XCTAssertTrue(wasCancelled)
    }

    func testRuntimeNormalizesUnknownEngineErrors() async throws {
        let conversationID = UUID()
        let runtime = ChatRuntime(
            engine: FailingInferenceEngine(),
            conversations: InMemoryConversationRepository(),
            resources: FixedResourceMonitor(condition: .nominal)
        )

        do {
            for try await _ in runtime.send(validCommand(conversationID: conversationID)) {}
            XCTFail("Expected the provider failure to be normalized.")
        } catch let error as ChatApplicationError {
            XCTAssertEqual(error, .inferenceFailed)
        } catch {
            XCTFail("Raw provider errors must not escape the application boundary: \(error)")
        }
    }

    func testRuntimeMapsTypedInferenceFailuresToApplicationErrors() async throws {
        let retryAfter = InferenceRetryAfter(seconds: 45)
        let cases: [(InferenceEngineError, ChatApplicationError)] = [
            (.authenticationRequired, .authenticationRequired),
            (.rateLimited(retryAfter: retryAfter), .rateLimited(retryAfterSeconds: 45)),
            (.rateLimited(retryAfter: nil), .rateLimited(retryAfterSeconds: nil)),
            (.networkUnavailable, .networkUnavailable),
            (.serviceUnavailable(retryAfter: retryAfter), .providerUnavailable(retryAfterSeconds: 45)),
            (.invalidResponse, .invalidProviderResponse),
            (.modelNotFound, .modelUnavailable),
            (.contextWindowExceeded, .contextWindowExceeded),
            (.unsupportedRequest, .unsupportedInferenceRequest)
        ]

        for (engineError, expectedError) in cases {
            let runtime = ChatRuntime(
                engine: TypedFailingInferenceEngine(error: engineError),
                conversations: InMemoryConversationRepository(),
                resources: FixedResourceMonitor(condition: .nominal),
                policy: ChatRuntimePolicy(maximumRetryAttempts: 0)
            )
            do {
                for try await _ in runtime.send(validCommand(conversationID: UUID())) {}
                XCTFail("Expected typed inference failure: \(engineError)")
            } catch let error as ChatApplicationError {
                XCTAssertEqual(error, expectedError)
            } catch {
                XCTFail("Typed inference errors must map to application errors: \(error)")
            }
        }
    }

    func testInferenceRetryAfterAcceptsOnlyBoundedPositiveValues() {
        XCTAssertEqual(InferenceRetryAfter(seconds: 1)?.seconds, 1)
        XCTAssertEqual(InferenceRetryAfter(seconds: 300)?.seconds, 300)
        XCTAssertNil(InferenceRetryAfter(seconds: 0))
        XCTAssertNil(InferenceRetryAfter(seconds: -1))
        XCTAssertNil(InferenceRetryAfter(seconds: 301))
    }

    func testRuntimeRetriesTransientFailureOnlyBeforeFirstEvent() async throws {
        let conversationID = UUID()
        let engine = RetrySequenceInferenceEngine(outcomes: [
            .failure(.networkUnavailable),
            .events([.textDelta("recovered"), .completed(.stop)])
        ])
        let runtime = ChatRuntime(
            engine: engine,
            conversations: InMemoryConversationRepository(),
            resources: FixedResourceMonitor(condition: .nominal),
            retrySleeper: ImmediateRuntimeSleeper()
        )

        var events: [ChatEvent] = []
        for try await event in runtime.send(validCommand(conversationID: conversationID)) {
            events.append(event)
        }

        XCTAssertEqual(engine.callCount, 2)
        XCTAssertEqual(events.count, 2)
        XCTAssertEqual(events.first, .textDelta("recovered"))
        guard case .completed(let completedMessage)? = events.last else {
            return XCTFail("Expected the retried response to complete.")
        }
        XCTAssertEqual(completedMessage.role, .assistant)
        XCTAssertEqual(completedMessage.content, "recovered")
    }

    func testRuntimeDoesNotRetryAfterAnyEventWasEmitted() async throws {
        let engine = RetrySequenceInferenceEngine(outcomes: [
            .eventsThenFailure([.textDelta("partial")], .networkUnavailable),
            .events([.textDelta("must not be emitted"), .completed(.stop)])
        ])
        let runtime = ChatRuntime(
            engine: engine,
            conversations: InMemoryConversationRepository(),
            resources: FixedResourceMonitor(condition: .nominal),
            retrySleeper: ImmediateRuntimeSleeper()
        )
        var events: [ChatEvent] = []

        do {
            for try await event in runtime.send(validCommand(conversationID: UUID())) {
                events.append(event)
            }
            XCTFail("A partially emitted response must not be retried.")
        } catch let error as ChatApplicationError {
            XCTAssertEqual(error, .networkUnavailable)
        }

        XCTAssertEqual(engine.callCount, 1)
        XCTAssertEqual(events, [.textDelta("partial")])
    }

    func testRuntimeDoesNotRetryAuthenticationOrUnclassifiedFailures() async throws {
        let engine = RetrySequenceInferenceEngine(outcomes: [
            .failure(.authenticationRequired),
            .events([.completed(.stop)])
        ])
        let runtime = ChatRuntime(
            engine: engine,
            conversations: InMemoryConversationRepository(),
            resources: FixedResourceMonitor(condition: .nominal),
            retrySleeper: ImmediateRuntimeSleeper()
        )

        do {
            for try await _ in runtime.send(validCommand(conversationID: UUID())) {}
            XCTFail("Authentication failures must not be retried.")
        } catch let error as ChatApplicationError {
            XCTAssertEqual(error, .authenticationRequired)
        }

        XCTAssertEqual(engine.callCount, 1)
    }

    func testRuntimeDeadlineCancelsInferenceAndReturnsDeadlineError() async throws {
        let conversationID = UUID()
        let engine = BlockingInferenceEngine()
        let sleeper = ManualRuntimeSleeper()
        let runtime = ChatRuntime(
            engine: engine,
            conversations: InMemoryConversationRepository(),
            resources: FixedResourceMonitor(condition: .nominal),
            policy: ChatRuntimePolicy(requestTimeout: .seconds(30)),
            sleeper: sleeper
        )
        let consumer = Task<ChatApplicationError?, Never> {
            do {
                for try await _ in runtime.send(validCommand(conversationID: conversationID)) {}
                return nil
            } catch let error as ChatApplicationError {
                return error
            } catch {
                return nil
            }
        }

        await fulfillment(of: [engine.started, sleeper.started], timeout: 2)
        await sleeper.advance()
        await fulfillment(of: [engine.terminated], timeout: 2)
        let result = await consumer.value
        XCTAssertEqual(result, .deadlineExceeded)
    }

    func testRuntimeReleasesConversationSlotAfterCancellation() async throws {
        let conversationID = UUID()
        let engine = SequentialBlockingInferenceEngine()
        let runtime = ChatRuntime(
            engine: engine,
            conversations: InMemoryConversationRepository(),
            resources: FixedResourceMonitor(condition: .nominal)
        )

        let firstConsumer = Task {
            do {
                for try await _ in runtime.send(validCommand(conversationID: conversationID)) {}
            } catch {
                // Cancellation is expected.
            }
        }
        await fulfillment(of: [engine.firstStarted], timeout: 2)
        await runtime.cancel(conversationID: conversationID)
        await fulfillment(of: [engine.firstTerminated], timeout: 2)
        await firstConsumer.value

        let secondConsumer = Task {
            do {
                for try await _ in runtime.send(validCommand(conversationID: conversationID)) {}
            } catch {
                // Cancellation is expected.
            }
        }
        await fulfillment(of: [engine.secondStarted], timeout: 2)
        await runtime.cancel(conversationID: conversationID)
        await fulfillment(of: [engine.secondTerminated], timeout: 2)
        await secondConsumer.value
    }

    func testRuntimeRejectsLocalModelWhenMemoryProfileIsMissingBeforePersistence() async throws {
        let conversationID = UUID()
        let repository = InMemoryConversationRepository()
        let runtime = ChatRuntime(
            engine: DeterministicInferenceEngine(events: [.completed(.stop)]),
            conversations: repository,
            resources: FixedResourceMonitor(condition: .nominal)
        )
        let command = SendMessageCommand(
            conversationID: conversationID,
            prompt: "Run local inference",
            model: .local(ModelDescriptor(
                displayName: "Unprofiled model",
                format: .gguf,
                localPath: "/models/unprofiled.gguf"
            )),
            configuration: .defaults
        )

        do {
            for try await _ in runtime.send(command) {}
            XCTFail("Local inference without a verifiable memory profile must be blocked.")
        } catch let error as ChatApplicationError {
            XCTAssertEqual(error, .resourcesUnavailable)
        }

        let stored = try await repository.conversation(id: conversationID)
        XCTAssertNil(stored)
    }

    func testRuntimeAllowsLocalModelWhenResourceAssessmentIsSafe() async throws {
        let conversationID = UUID()
        let repository = InMemoryConversationRepository()
        let runtime = ChatRuntime(
            engine: DeterministicInferenceEngine(events: [
                .textDelta("local answer"),
                .completed(.stop)
            ]),
            conversations: repository,
            resources: FixedResourceMonitor(condition: .nominal)
        )
        let profile = ModelRuntimeProfile(
            weightsBytes: 1_000,
            keyValueCacheBytes: 200,
            computeBufferBytes: 100,
            runtimeOverheadBytes: 100
        )
        let command = SendMessageCommand(
            conversationID: conversationID,
            prompt: "Run local inference",
            model: .local(ModelDescriptor(
                displayName: "Profiled model",
                format: .gguf,
                localPath: "/models/profiled.gguf",
                runtimeProfile: profile
            )),
            configuration: .defaults
        )

        var events: [ChatEvent] = []
        for try await event in runtime.send(command) {
            events.append(event)
        }

        XCTAssertEqual(events.count, 2)
        let stored = try await repository.conversation(id: conversationID)
        XCTAssertEqual(stored?.messages.map(\.role), [.user, .assistant])
    }

    func testRuntimeTreatsLengthFinishAsTruncatedAndDoesNotPersistAssistantMessage() async throws {
        let conversationID = UUID()
        let repository = InMemoryConversationRepository()
        let runtime = ChatRuntime(
            engine: DeterministicInferenceEngine(events: [
                .textDelta("partial answer"),
                .completed(.length)
            ]),
            conversations: repository,
            resources: FixedResourceMonitor(condition: .nominal)
        )

        do {
            for try await _ in runtime.send(validCommand(conversationID: conversationID)) {}
            XCTFail("A length-finished response must not be treated as complete.")
        } catch let error as ChatApplicationError {
            XCTAssertEqual(error, .responseTruncated)
        }

        let stored = try await repository.conversation(id: conversationID)
        XCTAssertEqual(stored?.messages.map(\.role), [.user])
        XCTAssertEqual(stored?.messages.first?.content, "What is dependency injection?")
    }

    private func validCommand(conversationID: UUID) -> SendMessageCommand {
        SendMessageCommand(
            conversationID: conversationID,
            prompt: "What is dependency injection?",
            model: .remote(
                connectionID: UUID(),
                provider: .openAI,
                modelID: "deterministic-test-model"
            ),
            configuration: .defaults
        )
    }
}

private actor RuntimeStartBarrier {
    private let participantCount: Int
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(participantCount: Int) {
        self.participantCount = participantCount
    }

    func wait() async {
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
            guard waiters.count == participantCount else { return }
            let ready = waiters
            waiters.removeAll()
            ready.forEach { $0.resume() }
        }
    }
}

private actor RecordingRuntimeToolExecutor: ToolExecuting {
    private var calls: [ToolCall] = []

    func execute(_ call: ToolCall) async throws -> ToolResult {
        calls.append(call)
        return ToolResult(callID: call.callID, content: "lookup-result", isError: false)
    }

    func recordedCalls() -> [ToolCall] { calls }
}

private actor RuntimeToolApprovalRecorder {
    private var requests: [PreparedToolCall] = []

    func approve(_ prepared: PreparedToolCall) -> Bool {
        requests.append(prepared)
        return true
    }

    func recordedRequests() -> [PreparedToolCall] { requests }
}

private final class RetrySequenceInferenceEngine: InferenceEngine, @unchecked Sendable {
    enum Outcome {
        case failure(InferenceEngineError)
        case events([InferenceEvent])
        case eventsThenFailure([InferenceEvent], InferenceEngineError)
    }

    private let outcomes: [Outcome]
    private let lock = NSLock()
    private var calls = 0
    private var requests: [InferenceRequest] = []

    init(outcomes: [Outcome]) {
        self.outcomes = outcomes
    }

    var identifier: String { "retry-sequence-test" }

    var callCount: Int {
        lock.withLock { calls }
    }

    var capturedRequests: [InferenceRequest] {
        lock.withLock { requests }
    }

    func stream(for request: InferenceRequest) -> AsyncThrowingStream<InferenceEvent, Error> {
        let outcome = lock.withLock { () -> Outcome in
            requests.append(request)
            let index = calls
            calls += 1
            return index < outcomes.count ? outcomes[index] : .failure(.invalidResponse)
        }

        return AsyncThrowingStream { continuation in
            switch outcome {
            case .failure(let error):
                continuation.finish(throwing: error)
            case .events(let events):
                events.forEach { continuation.yield($0) }
                continuation.finish()
            case .eventsThenFailure(let events, let error):
                events.forEach { continuation.yield($0) }
                continuation.finish(throwing: error)
            }
        }
    }
}

private struct ImmediateRuntimeSleeper: RuntimeSleeper {
    func sleep(for duration: Duration) async throws {
        try Task.checkCancellation()
    }
}

private final class HistoryCapturingInferenceEngine: InferenceEngine, @unchecked Sendable {
    private let lock = NSLock()
    private var storedMessages: [InferenceMessage]?

    var identifier: String { "history-capturing-test" }

    var capturedMessages: [InferenceMessage]? {
        lock.withLock { storedMessages }
    }

    func stream(for request: InferenceRequest) -> AsyncThrowingStream<InferenceEvent, Error> {
        lock.withLock { storedMessages = request.messages }
        return AsyncThrowingStream { continuation in
            continuation.yield(.textDelta("response"))
            continuation.yield(.completed(.stop))
            continuation.finish()
        }
    }
}

private struct DeterministicInferenceEngine: InferenceEngine {
    let events: [InferenceEvent]
    var identifier: String { "deterministic-test" }

    func stream(for request: InferenceRequest) -> AsyncThrowingStream<InferenceEvent, Error> {
        AsyncThrowingStream { continuation in
            for event in events {
                continuation.yield(event)
            }
            continuation.finish()
        }
    }
}

private enum TestProviderError: Error {
    case rejected
}

private struct TypedFailingInferenceEngine: InferenceEngine {
    let error: InferenceEngineError
    var identifier: String { "typed-failing-test" }

    func stream(for request: InferenceRequest) -> AsyncThrowingStream<InferenceEvent, Error> {
        AsyncThrowingStream { continuation in
            continuation.finish(throwing: error)
        }
    }
}

private struct FailingInferenceEngine: InferenceEngine {
    var identifier: String { "failing-test" }

    func stream(for request: InferenceRequest) -> AsyncThrowingStream<InferenceEvent, Error> {
        AsyncThrowingStream { continuation in
            continuation.finish(throwing: TestProviderError.rejected)
        }
    }
}

private final class BlockingInferenceEngine: InferenceEngine, @unchecked Sendable {
    let started = XCTestExpectation(description: "Inference stream started")
    let terminated = XCTestExpectation(description: "Inference stream terminated")
    var identifier: String { "blocking-test" }

    func stream(for request: InferenceRequest) -> AsyncThrowingStream<InferenceEvent, Error> {
        AsyncThrowingStream { continuation in
            continuation.onTermination = { @Sendable _ in
                self.terminated.fulfill()
            }
            self.started.fulfill()
        }
    }
}

private final class SequentialBlockingInferenceEngine: InferenceEngine, @unchecked Sendable {
    let firstStarted = XCTestExpectation(description: "First inference started")
    let secondStarted = XCTestExpectation(description: "Second inference started")
    let firstTerminated = XCTestExpectation(description: "First inference terminated")
    let secondTerminated = XCTestExpectation(description: "Second inference terminated")
    private let lock = NSLock()
    private var streamCount = 0

    var identifier: String { "sequential-blocking-test" }

    func stream(for request: InferenceRequest) -> AsyncThrowingStream<InferenceEvent, Error> {
        let index = lock.withLock {
            streamCount += 1
            return streamCount
        }
        return AsyncThrowingStream { continuation in
            continuation.onTermination = { @Sendable _ in
                if index == 1 {
                    self.firstTerminated.fulfill()
                } else if index == 2 {
                    self.secondTerminated.fulfill()
                }
            }
            if index == 1 {
                self.firstStarted.fulfill()
            } else if index == 2 {
                self.secondStarted.fulfill()
            }
        }
    }
}

private actor ManualRuntimeSleeper: RuntimeSleeper {
    let started = XCTestExpectation(description: "Runtime deadline sleeper started")
    private var continuations: [UUID: CheckedContinuation<Void, Error>] = [:]

    func sleep(for duration: Duration) async throws {
        let id = UUID()
        started.fulfill()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                continuations[id] = continuation
            }
        } onCancel: {
            Task { await self.cancel(id) }
        }
    }

    func advance() {
        let pending = Array(continuations.values)
        continuations.removeAll()
        pending.forEach { $0.resume() }
    }

    private func cancel(_ id: UUID) {
        continuations.removeValue(forKey: id)?.resume(throwing: CancellationError())
    }
}

private struct FixedResourceMonitor: ResourceMonitoring {
    let condition: ResourceThermalCondition

    func snapshot() async -> ResourceSnapshot {
        ResourceSnapshot(
            availableMemoryBytes: 1_000_000_000,
            thermalCondition: condition
        )
    }
}

private final class MutableThermalResourceMonitor: ResourceMonitoring, @unchecked Sendable {
    private let continuation: AsyncStream<ResourceThermalCondition>.Continuation
    private let changes: AsyncStream<ResourceThermalCondition>

    init() {
        let stream = AsyncStream.makeStream(of: ResourceThermalCondition.self)
        continuation = stream.continuation
        changes = stream.stream
    }

    func snapshot() async -> ResourceSnapshot {
        ResourceSnapshot(
            availableMemoryBytes: 1_000_000_000,
            thermalCondition: .nominal
        )
    }

    func thermalStateChanges() -> AsyncStream<ResourceThermalCondition> {
        changes
    }

    func send(_ condition: ResourceThermalCondition) {
        continuation.yield(condition)
    }
}

private actor InMemoryConversationRepository: ConversationRepository {
    private var records: [UUID: Conversation] = [:]

    func conversation(id: UUID) async throws -> Conversation? {
        records[id]
    }

    func summaries() async throws -> [ConversationSummary] {
        records.values.map(ConversationSummary.init).sorted {
            $0.updatedAt > $1.updatedAt
        }
    }

    func save(_ conversation: Conversation) async throws {
        records[conversation.id] = conversation
    }

    func deleteConversation(id: UUID) async throws {
        records.removeValue(forKey: id)
    }
}

