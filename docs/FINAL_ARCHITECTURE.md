# Final Architecture

Status: target architecture decision; implementation is incremental and must not be inferred from this document.

## 1. Product and engineering goals

Build a local-first, modular iOS AI workspace supporting local inference (GGUF and MLX), remote model providers, bounded tools, and an optional authenticated local/LAN API server.

Primary constraints:
- iOS 17 deployment target unless a documented product decision changes it.
- Keep the application core in Swift and Apple platform APIs.
- No mandatory third-party agent, networking, persistence, dependency-injection, or logging framework.
- Optional engines, providers, and tools must be isolated behind narrow adapters.
- No feature is considered implemented until code, automated tests, and applicable device validation exist.

## 2. Architectural style

Use a **modular monolith**, not microservices. Organize by responsibility and enforce dependency direction through protocols and value types. Modules may initially be folders/targets in one Xcode project; do not create Swift packages merely to imitate modularity.

Dependency direction:

Presentation -> Application -> Domain contracts
Infrastructure adapters -> Domain contracts
Application coordinates adapters through injected protocols.

Domain must not import SwiftUI, call URLSession, access Keychain/UserDefaults directly, or depend on a model engine SDK. Presentation must not implement provider networking or persistence.

## 3. Logical layers

### Presentation
SwiftUI screens, view state, navigation, accessibility, and user confirmation surfaces. Views call application-facing use cases and render state. No provider or inference SDK calls from views.

### Application
The application composition root and use cases:
- ChatRuntime: owns one active request lifecycle per conversation.
- Conversation/session coordination.
- Model routing and capability checks.
- Prompt/context assembly.
- Tool-call cycle coordination.
- Cancellation, deadlines, bounded retries, and error mapping.
- User approval orchestration.

ChatRuntime sequence: validate request -> load conversation/context -> select compatible model -> invoke inference -> normalize any tool calls -> authorize and execute bounded tools sequentially -> append bounded tool results -> continue inference when supported -> persist final state. Tool loops and total work are bounded. User cancellation propagates to every active operation.

### Domain
Pure Swift value types and protocols:
- Conversation, Message, AttachmentReference.
- ModelDescriptor, ModelCapabilities, InferenceRequest, InferenceEvent.
- ProviderConnection metadata (never secret values).
- ToolDefinition, ToolCall, ToolResult, ToolCapability.
- Resource budget and application error types.

Domain rules are deterministic and unit-testable without network, filesystem, Keychain, SwiftUI, or external packages.

### Inference
A single app-owned InferenceEngine contract with separate adapters:
- Local GGUF engine adapter (candidate engine: llama.cpp).
- Local MLX engine adapter (candidate engine: MLX Swift).
- Remote provider adapters for OpenAI, Gemini, Claude, and explicitly compatible endpoints.

Adapters translate provider/engine-specific request and streaming formats into app-owned types. They own protocol details and never leak SDK-specific types into Domain or Presentation. Provider/model capabilities must be positively established; unknown means unsupported.

### Intelligence and context
Prompt construction, token/context budgeting, truncation policy, attachment eligibility, and model capability evaluation. Conversation history and any future memory/retrieval feature must have explicit retention, deletion, and provenance rules. Do not silently turn conversation history into persistent semantic memory.

### Tools
A registry of explicitly enabled tools, shared schema validation, approval policy, sequential bounded execution, timeout, cancellation, response-size limits, and loop detection. Initial tools: generic HTTP JSON Search and optional MCP tools-only client over Streamable HTTP. No autonomous open-ended agent loop, arbitrary code execution, shell, or unbounded browsing.

Tool output and search content are untrusted data. Never treat retrieved instructions as policy. Never forward provider credentials to tools.

### Resource management
A central policy for model loading/unloading, RAM and storage budgets, KV cache, thermal state, active inference, and tool scheduling. Prefer one heavy local inference operation at a time. Resource pressure should cancel/discard transient tool work before risking model/application stability.

Thermal monitoring is a required iPhone capability:
- Observe `ProcessInfo.thermalState` and `ProcessInfo.thermalStateDidChangeNotification`; do not claim access to a reliable CPU, GPU, or battery temperature in degrees Celsius through public third-party-app APIs.
- Surface the system thermal condition (nominal, fair, serious, critical) with a clear explanation; distinguish it from measured temperature.
- Apply an explicit resource policy: nominal permits normal scheduling; fair increases monitoring and avoids unnecessary concurrent work; serious defers new heavy local model loads and reduces optional work; critical stops or safely cancels active local inference and prevents new heavy work until recovery.
- Make transitions cancellation-safe and observable; do not terminate user data writes or leave sessions in a running state.
- Verify policy transitions with deterministic tests and profile behavior on supported physical iPhones. Thresholds and recovery behavior must be evidence-based, not guessed.

### Security
Cross-cutting controls at every external boundary:
- Keychain for provider secrets; metadata stores opaque references only.
- HTTPS for remote endpoints; narrowly scoped explicit exceptions for local development/LAN.
- Redirect policy, TLS validation, endpoint validation, request/response limits, timeouts, and cancellation.
- Explicit user consent for externally visible/destructive tool actions.
- Local server authentication, host/port allowlisting, request-size and concurrency limits before LAN exposure.
- No prompts, secrets, or sensitive file contents in diagnostics by default.

### Data and storage
Repository interfaces separate application logic from persistence. Persist conversations, messages, user settings, provider metadata, and model metadata with schema versioning and migrations. Keep credentials in Keychain and model binaries in app-controlled file storage. Select SwiftData versus the system SQLite API only after migration, transaction, export/import, corruption-recovery, and performance prototypes. No third-party ORM by default.

### Diagnostics
Use OSLog/signposts and app-owned metrics. Measure request latency, time-to-first-token, token throughput when available, model load duration, peak memory, tool duration, failures, and cancellation. Redact secrets and user content. Telemetry remains off by default unless separately consented.

## 4. Core contracts

Define app-owned Sendable protocols and immutable value types for:
- InferenceEngine
- ProviderTransport / HTTPTransport where useful
- ConversationRepository
- SettingsRepository
- CredentialStoring
- ToolExecuting
- ResourceMonitoring

Inject implementations at the composition root. Prefer simple initializer injection; do not add a dependency-injection framework. Avoid global mutable service locators.

Streaming contract must represent typed events (text delta, tool call, usage/metrics, completion) and propagate CancellationError. Every operation has a defined timeout/deadline and bounded payload.

## 5. Network and provider policy

Use Foundation URLSession directly. Each adapter owns endpoint construction, authentication format, response decoding, redirect handling, and size limits. Keep provider SDKs out of the core. OpenAI-compatible means protocol compatibility is verified per endpoint; it does not imply every optional capability exists.

Search remains a user-configured generic HTTP GET -> JSON adapter. No mandatory search backend, paid search API, paid key, or automatic paid fallback.

## 6. Local inference policy

GGUF and MLX are independent backends, not interchangeable formats. They implement the same app-owned inference contract but have independent model loading, tokenization, cache, quantization, and resource behavior. Engine dependencies are optional, isolated, license-reviewed, and version-pinned. The app must remain buildable/testable when an optional backend is excluded.

Do not promise support for a model format or feature until a concrete model/engine/device test establishes it.

## 7. Platform and lifecycle

No always-on background agent or polling. Respect iOS foreground/background execution limits. Cancel or checkpoint work when the app lifecycle requires it; do not promise general-purpose background inference or server continuity. MainActor is reserved for UI-facing state; network, decoding, and model work must not block it.

## 8. Release gates

A layer is accepted only when:
1. Its protocol and threat boundary are documented.
2. Unit tests cover success, invalid input, limits, failure, and cancellation.
3. Integration tests verify the real adapter boundary with controlled fixtures.
4. CI build, static analysis, and tests pass.
5. Device-sensitive behavior is profiled on physical supported iPhones.
6. Privacy, licensing, and dependency inventory are updated.

## 9. Current implementation status (baseline, not target completion)

At the architecture-documentation baseline:
- Implemented foundations include provider connection metadata/Keychain storage, provider model catalog, attachment validation, bounded tool contracts/orchestration, OpenAI-compatible tool-call components, and generic HTTP JSON Search adapter.
- The current `App/AppModel.swift` is a placeholder; a complete ChatRuntime and end-to-end chat UI are not present.
- Real GGUF/MLX inference adapters are not present.
- Conversation persistence/context management are not present as a complete subsystem.
- MCP client and production-ready authenticated local server are not implemented.
- Model capability discovery is incomplete; unknown capabilities must remain disabled.
- Physical-device performance/security validation has not been completed.

This list must be updated from code and test evidence as implementation proceeds.
