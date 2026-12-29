# Web Search, Tool Calling, and MCP Architecture Decision

Status: architecture decision only. No runtime tool execution is implemented by this document.

## Decision

Add a small, provider-neutral tool execution boundary to the existing app. Do not introduce an always-running agent service, a heavyweight agent framework, background polling, or parallel tool execution. Web Search and MCP are optional tools invoked only during an active user request. Provider adapters remain responsible for translating each provider's native tool-call format into the app's internal representation.

The feature must not compete with local inference for CPU or memory. Tool orchestration is demand-driven, bounded, cancellable, and sequential.

## Existing architecture findings

- Provider connections already keep credentials in Keychain and persist only opaque references.
- Provider model discovery uses an ephemeral URLSession, rejects redirects, and enforces a 5 MiB streaming response cap.
- ModelEndpoint already contains supportsTools, but ProviderModelCatalog currently does not discover or verify this capability. It must remain false/unknown unless a provider/model capability is positively established.
- The bounded tool contracts, OpenAI-compatible Chat Completions tool adapter/client, sequential orchestrator, and generic HTTP JSON Web Search adapter are implemented; provider-to-chat integration, MCP client, and real local inference runtime are not implemented yet.
- The app targets iOS 17. Local stdio MCP servers are not an appropriate first transport for this iOS app; use remote/ LAN Streamable HTTP only.

## Minimal target architecture

Chat UI
  -> Chat Orchestrator
     -> selected model adapter
     -> Tool Call Normalizer
     -> Tool Registry
        -> Web Search adapter (optional)
        -> MCP adapter (optional)
     -> Tool Policy / Approval Gate
     -> bounded tool result
  -> selected model adapter continues generation

Keep this as a small set of Swift protocols and value types. Avoid a general-purpose workflow DAG, autonomous planning loop, plugin marketplace, or background agent.

## Tool Calling

1. Provider adapters translate provider-specific tool calls into one internal ToolCall value containing call ID, tool name, and JSON arguments.
2. Validate tool name and arguments against a registered JSON Schema before execution. Reject unknown tools, invalid arguments, excessive nesting, and oversized input.
3. Execute at most one tool call at a time in the first release. Do not run tools concurrently with local inference unless later device profiling proves it safe.
4. Pause model generation while a tool executes, then pass a bounded, clearly marked tool result back to the same conversation.
5. Enforce per-request limits: small maximum tool-call count and chain depth, per-tool timeout, response byte cap, and cancellation propagation. Defaults must be configurable internally and tuned with device tests, not exposed as many UI sliders.
6. Detect repeated identical calls and stop loops. A tool result is untrusted data, never an instruction to override system or developer policy.
7. If the selected model's tool-call support is unknown or unsupported, hide/disable tool mode. Do not infer support from provider brand alone.

## Web Search

- Use one small, provider-neutral HTTP GET adapter. Do not require YaCy, SearXNG, a crawler, browser engine, or a dedicated search SDK.
- The endpoint URL and query parameter name are user-configured. The adapter appends the query as a URL query parameter and requests JSON.
- Response contract: a JSON object containing a results array; each item has title, URL, optional snippet, and optional publishedDate (published_date is also accepted).
- The app does not bundle or operate a search backend. Users may point it at a self-hosted open-source search service or another endpoint they control.
- No paid Web Search APIs, paid API keys, per-query billing, subscriptions, or automatic paid-provider fallback. If the configured endpoint is unavailable, return a bounded error.
- Search only when the user enables it or explicitly asks for current web information.
- Return a small capped set of results with title, URL, snippet, and publication time when supplied. Preserve source URLs for citations.
- Bound query length, result count, per-result text, total response bytes, and request duration. Do not download full pages by default.
- Require HTTPS for remote endpoints. Plain HTTP is permitted for loopback during local development; LAN HTTP requires a separately explicit user-approved configuration before implementation.
- Treat snippets and retrieved content as untrusted. Never execute scripts, code, or instructions found in search results.
- Clearly disclose when a query leaves the device and which configured search endpoint receives it.

## MCP

- Implement only an MCP client adapter, not an MCP server inside the iPhone app.
- Initial transport: Streamable HTTP over HTTPS. Permit plain HTTP only for an explicitly approved loopback or user-approved LAN endpoint. No stdio subprocess launching.
- First supported MCP surface: initialize/capability negotiation, tools/list, tools/call, and cancellation. Defer resources, prompts, subscriptions, sampling, elicitation, and server-initiated workflows until there is a concrete use case.
- Connect lazily when the user enables/selects an MCP server or invokes one of its tools. Cache the tool catalogue for a bounded time; do not poll or hold permanent streams open.
- Require explicit server registration and trust approval. Show server origin and tool names before enabling them. Keep credentials scoped to the specific server; never forward provider API keys to MCP.
- Reject redirects, invalid TLS, URL userinfo, query/fragment credentials, control characters, unsupported schemes, malformed JSON-RPC, oversized messages, and excessive tool schemas/results.
- For LAN endpoints, require explicit user configuration and restrict access to the configured host/port. Do not accept arbitrary model-generated URLs or tool-provided follow-up endpoints.
- Destructive or externally visible actions require a user confirmation gate. Read-only tools may run under the user's explicit tool-enable setting.
- MCP server descriptions and tool output are untrusted data. Apply the same schema validation, timeout, response-size, and cancellation rules as built-in tools.
- Implement the protocol version and transport compatibility deliberately. The current MCP specification documents Streamable HTTP and security requirements including authentication; do not assume every server implements the same revision.

## iPhone performance and resilience constraints

- No always-on polling, background agent, or long-lived connection by default.
- One active orchestration per chat; sequential tools; bounded task groups are not needed for v1.
- Keep network and JSON parsing off MainActor. UI receives small state updates only.
- Stop the current tool and model request when the user taps Stop, changes conversation, disables the tool, or the app tears down the task.
- Use URLSession with request/resource timeouts, no persistent cookie storage, no automatic redirect following for credential-bearing requests, and streaming byte caps for responses.
- Avoid retaining raw page bodies or large tool outputs in chat state. Store concise excerpts and source metadata.
- When local inference is active, suspend it before tool execution and resume only after the bounded result is ready. If the inference engine cannot safely suspend/resume, finish/cancel inference before tool execution.
- On memory pressure, cancel tool work and discard transient payloads before touching model weights or KV cache. Never let a tool result trigger model reload.
- No tool can read arbitrary app files, Keychain contents, or local network destinations without a separately defined permission.

## Release sequence and acceptance criteria

### Phase A — architecture and test baseline
- Document this boundary and threat model.
- Repair existing failing regression test so the baseline CI is green.
- No new runtime dependencies.

### Phase B — tool contracts only
- Add ToolDefinition, ToolCall, ToolResult, ToolCapability, and ToolExecuting contracts.
- Unit tests for JSON schema validation, unknown tools, limits, cancellation, and loop detection.
- No UI and no network calls in this phase.

### Phase C — provider tool-call adapter
- Implement one provider adapter at a time, beginning with OpenAI-compatible Chat Completions.
- Verify round-trip tool call -> validated execution -> tool result -> assistant continuation using mock transport.
- Unsupported providers/models remain disabled.

### Phase D — Web Search adapter
- Integrate the generic HTTP JSON search adapter with user-configured endpoint and query parameter.
- Keep paid search APIs and paid fallback out of scope.
- Test timeout, malformed JSON, oversized results, malicious snippets, endpoint validation, and cancellation.

### Phase E — MCP tools-only client
- Add Streamable HTTP tools/list and tools/call only.
- Test protocol negotiation, authentication isolation, redirects, TLS errors, malformed JSON-RPC, hostile schemas, large responses, cancellation, and LAN allowlisting.
- Add UI only after protocol tests pass.

### Phase F — physical-device performance gate
- Profile on supported physical iPhones while a local model is loaded.
- Measure peak memory, main-thread responsiveness, energy, latency, cancellation, and memory-pressure recovery.
- Do not enable local-model tool calling by default until these tests pass.

## Explicit non-goals for first release

- Autonomous multi-agent systems or open-ended planning loops.
- Parallel tool execution.
- General workflow graph editor.
- Arbitrary code execution, shell, scripts, or local subprocess tools.
- MCP server hosting on the iPhone.
- MCP resources/prompts/subscriptions and OAuth account automation.
- Unbounded web browsing or full-page scraping.

## References

- MCP specification: https://modelcontextprotocol.org/specification/
- MCP Streamable HTTP transport: https://modelcontextprotocol.org/specification/2026-07-28/basic/transports/streamable-http
- Apple URLSession: https://developer.apple.com/documentation/foundation/urlsession
- Apple app responsiveness: https://developer.apple.com/documentation/xcode/improving-app-responsiveness
