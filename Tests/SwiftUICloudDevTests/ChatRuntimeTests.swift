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

    func testInvalidRequestDoesNotPersistNewUserMessage() async throws {
        let conversationID = UUID()
        let repository = InMemoryConversationRepository()
        let existingMessages = (0..<InferenceRequest.maximumMessages).map { index in
            ConversationMessage(role: .user, content: "Existing message \(index)")
        }
        try await repository.save(Conversation(id: conversationID, messages: existingMessages))

        let runtime = ChatRuntime(
            engine: DeterministicInferenceEngine(events: [.completed(.stop)]),
            conversations: repository,
            resources: FixedResourceMonitor(condition: .nominal)
        )

        do {
            for try await _ in runtime.send(validCommand(conversationID: conversationID)) {}
            XCTFail("A request exceeding the message limit must be rejected.")
        } catch let error as ChatApplicationError {
            guard case .invalidCommand = error else {
                return XCTFail("Expected invalidCommand, received \(error).")
            }
        }

        let stored = try await repository.conversation(id: conversationID)
        XCTAssertEqual(stored?.messages.count, InferenceRequest.maximumMessages)
        XCTAssertEqual(stored?.messages.last?.content, "Existing message \(InferenceRequest.maximumMessages - 1)")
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

    func testRuntimeRejectsCriticalThermalConditionBeforePersistence() async throws {
        let conversationID = UUID()
        let repository = InMemoryConversationRepository()
        let dependencies = AppCompositionRoot.makeDependencies(
            engine: DeterministicInferenceEngine(events: [.completed(.stop)]),
            conversations: repository,
            resources: FixedResourceMonitor(condition: .critical)
        )

        do {
            for try await _ in dependencies.sendMessage.send(validCommand(conversationID: conversationID)) {}
            XCTFail("Expected critical thermal condition to block inference.")
        } catch let error as ChatApplicationError {
            XCTAssertEqual(error, .resourcesUnavailable)
        }

        let stored = try await repository.conversation(id: conversationID)
        XCTAssertNil(stored)
    }

    func testRuntimeRejectsToolCallsUntilApprovalAndExecutionPipelineExists() async throws {
        let conversationID = UUID()
        let repository = InMemoryConversationRepository()
        let call = ToolCall(
            callID: "call-1",
            name: "external_action",
            arguments: .object([:])
        )
        let dependencies = AppCompositionRoot.makeDependencies(
            engine: DeterministicInferenceEngine(events: [.toolCall(call), .completed(.toolCalls)]),
            conversations: repository,
            resources: FixedResourceMonitor(condition: .nominal)
        )

        do {
            for try await _ in dependencies.sendMessage.send(validCommand(conversationID: conversationID)) {}
            XCTFail("Unapproved tool calls must not execute.")
        } catch let error as ChatApplicationError {
            XCTAssertEqual(error, .toolExecutionFailed)
        }

        let stored = try await repository.conversation(id: conversationID)
        XCTAssertEqual(stored?.messages.map(\.role), [.user])
    }

    func testRuntimeRejectsConcurrentRequestForSameConversation() async throws {
        let conversationID = UUID()
        let engine = BlockingInferenceEngine()
        let runtime = ChatRuntime(
            engine: engine,
            conversations: InMemoryConversationRepository(),
            resources: FixedResourceMonitor(condition: .nominal)
        )
        let firstConsumer = Task {
            do {
                for try await _ in runtime.send(validCommand(conversationID: conversationID)) {}
            } catch {
                // Cancellation is expected after the duplicate-request assertion.
            }
        }

        await fulfillment(of: [engine.started], timeout: 2)

        do {
            for try await _ in runtime.send(validCommand(conversationID: conversationID)) {}
            XCTFail("A second request for the same conversation must be rejected.")
        } catch let error as ChatApplicationError {
            XCTAssertEqual(error, .requestAlreadyRunning)
        }

        await runtime.cancel(conversationID: conversationID)
        await fulfillment(of: [engine.terminated], timeout: 2)
        await firstConsumer.value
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
            (.unsupportedRequest, .unsupportedInferenceRequest)
        ]

        for (engineError, expectedError) in cases {
            let runtime = ChatRuntime(
                engine: TypedFailingInferenceEngine(error: engineError),
                conversations: InMemoryConversationRepository(),
                resources: FixedResourceMonitor(condition: .nominal)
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

    func testRuntimeCompletesToolRoundTripAndContinuesInference() async throws {
        let conversationID = UUID()
        let call = ToolCall(
            callID: "call-weather-1",
            name: "lookup_weather",
            arguments: .object(["query": .string("Istanbul")])
        )
        let definition = ToolDefinition(
            name: "lookup_weather",
            description: "Look up current weather.",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "query": .object(["type": .string("string"), "maxLength": .number(64)])
                ]),
                "required": .array([.string("query")]),
                "additionalProperties": .bool(false)
            ]),
            capability: .readOnly
        )
        let engine = SequencedInferenceEngine(responses: [
            [.toolCall(call), .completed(.toolCalls)],
            [.textDelta("The weather is sunny."), .completed(.stop)]
        ])
        let executor = SuccessfulToolExecutor()
        let repository = InMemoryConversationRepository()
        let runtime = ChatRuntime(
            engine: engine,
            conversations: repository,
            resources: FixedResourceMonitor(condition: .nominal),
            registeredTools: [definition],
            toolUseEnabled: true,
            toolExecutor: executor
        )

        var events: [ChatEvent] = []
        for try await event in runtime.send(validCommand(conversationID: conversationID)) {
            events.append(event)
        }

        XCTAssertEqual(engine.recordedRequests().count, 2)
        let secondRequest = try XCTUnwrap(engine.recordedRequests().last)
        XCTAssertTrue(secondRequest.messages.contains {
            $0.role == .assistant && $0.toolCalls == [call]
        })
        XCTAssertTrue(secondRequest.messages.contains {
            $0.role == .tool && $0.toolCallID == call.callID && $0.content == "Weather: sunny."
        })
        let executedCalls = await executor.recordedCalls()
        XCTAssertEqual(executedCalls, [call])

        guard case .completed(let completedMessage)? = events.last else {
            return XCTFail("Expected the assistant to continue after tool execution.")
        }
        XCTAssertEqual(completedMessage.content, "The weather is sunny.")
        let stored = try await repository.conversation(id: conversationID)
        XCTAssertEqual(stored?.messages.map(\\.role), [.user, .assistant])
        XCTAssertEqual(stored?.messages.last?.content, "The weather is sunny.")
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

private final class RetrySequenceInferenceEngine: InferenceEngine, @unchecked Sendable {
    enum Outcome {
        case failure(InferenceEngineError)
        case events([InferenceEvent])
        case eventsThenFailure([InferenceEvent], InferenceEngineError)
    }

    private let outcomes: [Outcome]
    private let lock = NSLock()
    private var calls = 0

    init(outcomes: [Outcome]) {
        self.outcomes = outcomes
    }

    var identifier: String { "retry-sequence-test" }

    var callCount: Int {
        lock.withLock { calls }
    }

    func stream(for request: InferenceRequest) -> AsyncThrowingStream<InferenceEvent, Error> {
        let outcome = lock.withLock { () -> Outcome in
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
            availableStorageBytes: 10_000_000_000,
            thermalCondition: condition
        )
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


private final class SequencedInferenceEngine: InferenceEngine, @unchecked Sendable {
    private let lock = NSLock()
    private var responses: [[InferenceEvent]]
    private var requests: [InferenceRequest] = []

    init(responses: [[InferenceEvent]]) {
        self.responses = responses
    }

    var identifier: String { "sequenced-tool-roundtrip-test" }

    func stream(for request: InferenceRequest) -> AsyncThrowingStream<InferenceEvent, Error> {
        let events = lock.withLock { () -> [InferenceEvent] in
            requests.append(request)
            return responses.isEmpty ? [] : responses.removeFirst()
        }
        return AsyncThrowingStream { continuation in
            events.forEach { continuation.yield($0) }
            continuation.finish()
        }
    }

    func recordedRequests() -> [InferenceRequest] {
        lock.withLock { requests }
    }
}

private actor SuccessfulToolExecutor: ToolExecuting {
    private var calls: [ToolCall] = []

    func execute(_ call: ToolCall) async throws -> ToolResult {
        calls.append(call)
        return ToolResult(
            callID: call.callID,
            content: "Weather: sunny.",
            isError: false
        )
    }

    func recordedCalls() -> [ToolCall] { calls }
}
