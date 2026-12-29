# Final Architecture

Status: accepted architectural direction for the staged roadmap. This document distinguishes current V1 implementation from optional future roadmap stages; planned capabilities are not current product capabilities or release claims. `docs/IMPLEMENTATION_ROADMAP.md` governs scope and stage acceptance, while §9 records the implementation snapshot.

## 1. Product and engineering goals

Build a modular iOS AI workspace. Current V1 is a cloud-provider client with local conversation storage, explicit user-controlled tools, and privacy/security boundaries. Optional local inference (GGUF/MLX), MCP, and an authenticated local/LAN API server are separate later roadmap stages, not current implemented V1 capabilities.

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
A single app-owned `InferenceEngine` contract isolates inference from Domain and Presentation.

Current V1 implementation:
- OpenAI-compatible Chat Completions transport with SSE streaming and explicit capability validation.

Planned optional roadmap work, not currently implemented:
- Native Gemini and Claude adapters.
- GGUF/llama.cpp and MLX local adapters, separately evaluated for licensing, dependencies, supported devices, and conformance.

Adapters translate provider/engine-specific request and streaming formats into app-owned types. They own protocol details and never leak SDK-specific types into Domain or Presentation. Provider/model capabilities must be positively established; unknown means unsupported.

### Intelligence and context
Prompt construction, token/context budgeting, truncation policy, attachment eligibility, and model capability evaluation. Conversation history and any future memory/retrieval feature must have explicit retention, deletion, and provenance rules. Do not silently turn conversation history into persistent semantic memory.

### Tools
A registry of explicitly enabled tools, shared schema validation, approval policy, sequential bounded execution, timeout, cancellation, response-size limits, and loop detection. Current V1 includes user-configured generic HTTP JSON Search and bounded tool calling with approval gates. The optional MCP tools-only Streamable HTTP client is a later Stage 7 item and is not implemented. No autonomous open-ended agent loop, arbitrary code execution, shell, or unbounded browsing.

Tool output and search content are untrusted data. Never treat retrieved instructions as policy. Never forward provider credentials to tools.

### Resource management
The architecture reserves a central policy boundary for RAM/storage budgets, thermal state, active inference, and tool scheduling. Local-model loading, KV-cache residency, and heavy local-inference scheduling apply only if optional Stage 5 local engines are implemented; they are not evidence that local inference currently exists.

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
- A local/LAN server is not part of current V1. If Stage 8 is implemented, authentication, host/port allowlisting, request-size and concurrency limits, and independent security review are mandatory before exposure.
- No prompts, secrets, or sensitive file contents in diagnostics by default.

### Data and storage
Repository interfaces separate application logic from persistence. Current V1 uses the operating system SQLite library (`libsqlite3` / `SQLite3`) behind the conversation repository, with schema migrations, transactions, WAL, integrity checks, and controlled recovery. Versioned JSON remains the archive interchange format and legacy-import source. SQLite is the accepted backend; SwiftData selection is not open. Credentials remain in Keychain. Model-binary storage applies only if a future local-inference stage is implemented. No third-party ORM by default.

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

## 6. Optional local-inference policy (future Stage 5)

GGUF and MLX are independent backends, not interchangeable formats. If implemented, they must conform to the same app-owned inference contract while retaining independent model loading, tokenization, cache, quantization, and resource behavior. Engine dependencies must be optional, isolated, license-reviewed, and version-pinned. The app must remain buildable/testable when an optional backend is excluded.

Neither backend is currently implemented. Do not promise support for a model format or feature until a concrete model/engine/device test establishes it.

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

## 9. Current implementation status (snapshot: 2026-12-30)

Implemented in the current V1 codebase:
- SwiftUI iOS 17+ application using the modular-monolith structure and centralized composition root.
- App-owned Domain/Application contracts and injected `ChatRuntime` with bounded request lifecycle, cancellation, retry, timeout, and sequential tool orchestration.
- OpenAI-compatible Chat Completions adapter with SSE streaming, normalized errors, and positive capability checks.
- SQLite conversation persistence behind the repository boundary, including transactions, WAL, schema migrations, integrity checks, and explicit recovery/restore behavior.
- Bounded versioned JSON archive import/export, validation before mutation, and explicit replacement consent.
- Keychain-backed provider credentials; persisted provider metadata contains opaque credential references, not raw API keys.
- User-configured generic HTTP JSON Search, bounded tool calling/approval gates, attachments, privacy controls, and bounded in-memory diagnostics.

Not implemented / explicitly deferred roadmap capabilities:
- Native Gemini and Claude adapters.
- GGUF/llama.cpp and MLX local-inference adapters.
- MCP client.
- Authenticated local/LAN API server.
- StoreKit, paid licensing/activation, paid signing, and App Store submission.

Validation boundary:
- GitHub-hosted iOS Simulator/Xcode CI is not physical-device acceptance.
- Physical-device critical journeys and human acceptance remain deferred to P11.
- Stage completion is determined by roadmap acceptance evidence, not by this inventory alone.

Update this snapshot whenever code or exact-commit validation materially changes.
