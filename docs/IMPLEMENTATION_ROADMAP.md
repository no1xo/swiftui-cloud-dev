# Implementation Roadmap

Status: staged delivery plan. A roadmap item is not implemented until its code, tests, and acceptance evidence exist.

## Working rules

- Work only on `scaffold/ios-app` until explicit release/merge approval.
- One bounded stage at a time; report evidence and obtain user review before moving to the next stage.
- No PR or merge without explicit approval.
- Keep each change independently testable; do not add a dependency without a Dependency Policy decision record.
- CI must finish green before a stage is called successful.
- Do not claim physical-device, App Store, penetration-test, or runtime capability without evidence.

## Stage 0 — Architecture and dependency baseline

Status: completed as documentation baseline.

Deliverables:
- `docs/FINAL_ARCHITECTURE.md`
- `docs/DEPENDENCY_POLICY.md`
- `docs/IMPLEMENTATION_ROADMAP.md`
- Baseline inventory of source files, package manifests/lockfiles, build tools, workflow actions, and platform requirements.

Acceptance:
- Documents distinguish implemented code from planned architecture.
- Dependency policy covers runtime and build/CI supply chain.
- No application source/runtime dependency changes in this stage.

## Stage 1 — Stabilize build and dependency supply chain

Status: CI/toolchain baseline verified; supply-chain inventory remains partially open.

Completed and evidenced:
- Checkout action pinned to immutable SHA `3d3c42e5aac5ba805825da76410c181273ba90b1` (v7.0.1).
- XcodeGen 2.49.1 installed from a checksum-verified release archive (SHA-256 `85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b`); required resources are preserved and version checked.
- CI validates Xcode 26.6 / build 17F113; successful run reported Swift 6.3.3.
- Clean hosted checkout generated the Xcode project, passed Xcode static analysis, built and ran unit tests.
- CI run `50657437744` on commit `cd873f5ef5596c9897843e082ebd9d777c58bb3b` completed successfully.
- XCTest executed 88 tests with zero failures.
- `project.yml` declares no external Swift package dependencies; root `Package.resolved` is absent at the inspected revision.
- Workflow uses least-privilege `contents: read`, a 30-minute timeout, and logs the selected iPhone simulator.

Open acceptance items:
- Added `docs/BUILD_DEPENDENCY_INVENTORY.md`, a reviewable point-in-time inventory of the application tree, workflow action, XcodeGen release, and its 11 resolved package pins. It is explicitly not a generated SPDX/CycloneDX SBOM.
- Reviewed XcodeGen 2.49.1 source tag/commit, MIT license, release archive checksum, and license files for all 11 resolved pins; license types and immutable revisions are recorded in the inventory.
- Tracked repository tree contains no vendored third-party source or checked-in binary frameworks/XCFrameworks. Recheck on every dependency/tree change.
- Simulator decision recorded: retain first-available-iPhone selection for now; a fixed simulator matrix is deferred until a supported model is selected and its availability is validated. This is a documented limitation, not a fixed matrix.
- Still open: automated vulnerability/advisory scanning for XcodeGen's resolved build-tool graph and GitHub Actions dependencies; machine-generated SPDX/CycloneDX SBOM; mutable `macos-26` runner image and lack of bit-for-bit reproducibility.

Stage 1 is not declared fully closed until the open inventory and audit items are resolved or explicitly accepted as scoped limitations. Do not begin Stage 2 implementation before the user reviews the Stage 1 evidence and explicitly authorizes the next stage.

## Stage 2 — Domain and application contracts

Tasks:
- Define conversation/message/session value types.
- Define InferenceEngine and typed streaming events.
- Define repository, resource-monitoring, and application use-case contracts.
- Establish composition root and initializer-based dependency injection.
- Keep contracts independent of SwiftUI, URLSession, Keychain, and engine SDK types.

Acceptance:
- Contract tests and compile-time checks.
- Mock inference engine can drive a complete deterministic runtime test.
- No real provider or inference SDK required by core tests.

## Stage 3 — Chat Runtime and lifecycle

Tasks:
- Implement one active request lifecycle per conversation.
- Streaming, cancellation propagation, deadlines, bounded retry policy, and error normalization.
- Integrate provider tool-call normalization with bounded sequential tool execution.
- Add loop/call-count/depth/output limits and approval gates.

Acceptance:
- End-to-end mock conversation test including tool call and assistant continuation.
- Cancellation stops model and tool operations.
- Timeout and malformed provider/tool response tests pass.
- UI remains responsive under streaming.

## Stage 4 — Conversation persistence and context manager

Tasks:
- Prototype SwiftData against system SQLite API using real migration/export/recovery cases.
- Select and document persistence backend based on test results, not preference.
- Implement versioned schema, transactions, migration, deletion, export/import, and context budgeting.

Acceptance:
- Migration tests across supported schema versions.
- Interrupted writes do not corrupt conversation history.
- Export/import round-trip and deletion tests pass.
- No secrets or model binary contents stored in conversation records.

## Stage 5 — Inference backends

Tasks:
- Implement remote provider adapters against app-owned inference contracts.
- Integrate GGUF and MLX as separate optional local adapters after license/dependency approval.
- Implement model loading, streaming, cancellation, unload, and model metadata validation.

Acceptance:
- Shared inference conformance suite passes for each backend.
- Unsupported capabilities are reported as unsupported.
- Engine failure does not crash unrelated provider paths.
- Real supported-device model load/generation/unload tests pass.

## Stage 6 — Resource and device lifecycle management

Tasks:
- Central RAM/storage/thermal monitoring policy.
- KV cache and model residency policy.
- Serialize heavy local inference and coordinate tools.
- Foreground/background cancellation and cleanup behavior.

Acceptance:
- Physical-device tests under memory pressure, low storage, thermal changes, app backgrounding, and cancellation.
- No main-thread blocking in profiled critical paths.
- Measured budgets and thresholds documented per supported device class.

## Stage 7 — Tools, MCP, and search integration

Tasks:
- Complete generic HTTP JSON Search settings and user-triggered connection test.
- Implement optional MCP tools-only Streamable HTTP client with server trust and credential isolation.
- Share schema validation, timeouts, output caps, cancellation, and approval policy.

Acceptance:
- Hostile endpoint, redirect, malformed JSON/JSON-RPC, oversized payload, timeout, and cancellation tests.
- Tool output remains untrusted and bounded.
- No paid search API or mandatory search backend.
- MCP remains optional and cannot access arbitrary files or local destinations without separate permission.

## Stage 8 — Local/LAN server and security boundary

Tasks:
- Define server protocol and threat model.
- Add authentication, explicit bind/address controls, host allowlist, rate/concurrency limits, request-size limits, and safe shutdown.
- Keep server disabled by default until security gates pass.

Acceptance:
- Authentication and authorization tests.
- LAN exposure and abuse-resistance tests on physical devices.
- No arbitrary unauthenticated network access.
- Independent security review before production exposure.

## Stage 9 — Product UI, privacy, and release hardening

Tasks:
- Integrate chat, model management, provider profiles, tools, diagnostics, and settings.
- Complete privacy/terms/consent flows and data lifecycle controls.
- Run accessibility, localization, crash, performance, and App Store readiness checks.

Acceptance:
- Full critical user journeys pass on supported physical devices.
- Privacy disclosures match actual data flows.
- No unresolved critical/high security or license issue.
- Release checklist and rollback plan approved.

## Current implementation status

The CI/toolchain baseline is verified, but the full supply-chain inventory is not yet complete. The application has foundational provider, credential, attachment, tool-contract, and search components. It does not yet contain a complete ChatRuntime, real GGUF/MLX inference adapters, complete conversation persistence/context management, an MCP client, or a production-ready authenticated local server. These remain future stages, not delivered capabilities.
