# Context Budgeting — Design and Dependency Decision

Status: design decision only. No tokenizer dependency or runtime truncation is implemented by this document.

## Verified current state

- `ModelEndpoint.contextWindow` is optional metadata and is exposed through `ModelEndpoint.inferenceCapabilities.contextWindowTokens`.
- The current `SendMessageCommand` does not carry context-window metadata into `ChatRuntime`.
- `ChatRuntime` currently maps the complete persisted conversation history into `InferenceRequest.messages`; `ChatRuntimeTests.testRuntimePassesCompleteSQLiteConversationHistoryWithoutMessageCountCap` explicitly verifies that behavior.
- The OpenAI-compatible adapter maps provider context-limit responses to the provider-neutral `contextWindowExceeded` error. The current user-facing error explicitly says that history was not deleted or shortened and recommends selecting a model with a larger context window.
- There is no model/tokenizer registry or token-counting abstraction in the runtime.
- The app accepts multimodal attachments and bounded tool schemas/results. A text-only estimate cannot be treated as a complete context estimate for these requests.

## Required invariants

1. Persisted conversation history is canonical and must never be deleted, rewritten, or summarized merely to fit a request context.
2. Context selection may construct a request-only projection. It must not mutate SQLite records, archive data, attachments, or conversation ordering.
3. Never estimate token count from characters, words, or UTF-8 byte ratios and present it as exact.
4. A tokenizer must be positively mapped to the exact model family/revision. Provider branding or an OpenAI-compatible API shape is not sufficient evidence of tokenizer compatibility.
5. Count all model-visible content: message roles/framing, tool schemas, tool-call arguments, tool results, and multimodal payload accounting. Reserve output capacity and a documented safety margin.
6. Trimming, if enabled, removes only complete oldest conversational turns. It must preserve the current user turn, required system instructions, and structurally complete assistant tool-call/result groups.
7. If the current turn alone exceeds the supported budget, fail with a clear context-limit error; do not silently truncate the user's current prompt or attachments.
8. If tokenizer or context-window metadata is unknown, do not claim that local context budgeting is active. Preserve the current fail-closed provider error path.
9. Token counting must be deterministic, bounded in CPU/memory, cancellable where asynchronous loading is needed, and must not require sending conversation content to a third-party tokenizer service.

## Proposed runtime boundary

Introduce an app-owned `ContextTokenCounting` protocol and a model/tokenizer registry. The registry returns an estimator only when a verified mapping exists for the selected provider, model identifier, tokenizer encoding, and multimodal mode.

The context manager receives the complete in-memory conversation projection plus tool definitions and returns either:
- the unchanged request projection when it fits;
- a request-only projection with complete old turns removed, while preserving the canonical persisted history; or
- a typed context-budget failure when the protected/current turn cannot fit or exact accounting is unavailable for a required modality.

The model context window must come from explicit, validated model metadata. Output reserve and safety margin must be policy values with unit tests; they must not be guessed per provider. Context trimming must be observable to the user and diagnostic-safe, without recording prompt text or tool payloads.

## Dependency evaluation (no dependency adopted)

The existing dependency policy requires a written decision before adding any third-party package. Initial public-source review found:

- [DePasqualeOrg/swift-tiktoken](https://github.com/DePasqualeOrg/swift-tiktoken) is MIT-licensed and pure Swift, but its public commit history currently contains only its initial commit. It implements OpenAI tiktoken encodings; it is not a general tokenizer for arbitrary OpenAI-compatible models.
- [narner/TiktokenSwift](https://github.com/narner/TiktokenSwift) is MIT-licensed and wraps the Rust tiktoken implementation through UniFFI. Its package includes binary targets; the repository's latest push shown by GitHub is 2025-08-12. It also targets OpenAI tiktoken encodings, not arbitrary model tokenizers.
- [DePasqualeOrg/swift-tokenizers](https://github.com/DePasqualeOrg/swift-tokenizers) is the strongest current pilot candidate for arbitrary model-specific tokenizers: release 0.9.0 (2026-12-28), Apache-2.0, Swift tools 6.2+, iOS 17+/macOS 14+/Linux, local `tokenizer.json` loading, chat-template application, and tool-template support. Its Rust static-library artifactbundle is pinned by SHA-256 `25a9972c4c79a267500bfde5f4e9698b90168d9f2e3c327486892b89fdaf2a81`; the Rust source pins `tokenizers` 1.0.1 and a custom UniFFI fork revision. The package manifest includes `swift-hf-api` for its test target; its HubClient tests are gated off on Linux Swift 6.2/6.3 due a documented swift-corelibs-foundation crash, so our pilot must use only local tokenizer assets and must verify the offline tokenization path on both required runners. The 0.9.0 migration changes tokenizer behavior for some model files and requires explicit compatibility tests. This package is a candidate, not an approved dependency.

These are candidates for evaluation, not approved dependencies. None is adopted by this decision. A tiktoken-only dependency cannot safely budget arbitrary OpenAI-compatible model IDs. A generic Hugging Face tokenizer wrapper still requires the exact tokenizer assets and model/chat template; it does not automatically solve provider-specific message framing or multimodal token accounting.

## Acceptance gates before implementation

- Select an explicit supported model/tokenizer matrix and record positive evidence for each mapping.
- Complete the dependency decision record required by `docs/DEPENDENCY_POLICY.md`, including immutable revision, license, transitive graph, binary/source provenance, iOS/Linux compatibility, size, security, maintenance, and removal plan.
- Thread validated context-window and tokenizer identity metadata through model selection, `SendMessageCommand`, and `ChatRuntime`.
- Add deterministic tests for exact token counts, framing/tool overhead, unknown model mapping, multimodal behavior, output reserve, safety margin, complete-turn trimming, current-turn overflow, cancellation, and preservation of persisted history.
- Verify the provider request actually sent matches the counted projection. Keep provider-side context errors as a final safety net.
- Keep unknown models and unsupported modalities on the existing no-truncation/provider-error path until a verified estimator exists.

## Decision

Recommended next experiment: a bounded pilot of `swift-tokenizers` 0.9.0, pinned to the immutable release and its artifact checksum, using only user-supplied/local tokenizer files (no automatic Hugging Face Hub fetch and no runtime dependency on `swift-hf-api`). The pilot must verify supported tokenizer/chat-template fixtures, offline Linux/macOS builds, artifact size, privacy manifest inheritance, and exact token counts against upstream reference fixtures. It must not claim support for models whose tokenizer/template assets are absent or mismatched.

No dependency is adopted by this design-only change. The repository dependency policy requires this decision record to be reviewed before the package is added. Stage 4 context-budget acceptance remains open until the pilot/dependency decision is approved and the implementation passes the acceptance gates above.
