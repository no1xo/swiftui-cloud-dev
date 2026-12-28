# Implementation Roadmap

Status: staged delivery plan. A roadmap item is not implemented until its code, tests, and acceptance evidence exist.

## Working rules

- Work only on `scaffold/ios-app` until explicit release/merge approval.
- Execute the already-authorized roadmap continuously through P11 in dependency order; do not pause for routine approval or progress reports.
- Keep each implementation slice bounded and reviewable; batch related source, focused tests, and necessary handoff/roadmap updates into coherent commits.
- Run targeted validation before each commit and wait for its applicable GitHub-hosted CI to finish before creating the next commit.
- Stop only for a genuine blocker, security/scope change, missing required external/legal input, or paid/irreversible action.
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

Status: CI, machine-readable SBOM generation/retention, and automated dependency scanning verified; final acceptance remains open for hosted-runner, simulator, and legal-review limitations.

Completed and evidenced:
- XcodeGen 2.49.1 installed from a checksum-verified release archive (SHA-256 `85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b`); required resources are preserved and version checked.
- iOS CI uses native Git checkout with a step-scoped, read-only `GITHUB_TOKEN`; no external GitHub Actions `uses:` dependency remains in either workflow.
- CI validates Xcode 26.6 / build 17F113; successful run `50659821877` used Swift 6.3.3, passed Xcode static analysis, and executed 88 XCTest cases with zero failures.
- Supply-chain run `50660189519` completed successfully. Syft 1.58.0 generated SPDX JSON and CycloneDX JSON with 12 entries each (XcodeGen root + 11 resolved package pins); both full JSON documents and the OSV JSON are embedded in the GitHub Actions run summary.
- OSV-Scanner 2.8.0 scanned XcodeGen's 11 resolved package pins and returned exit code 0: packages were found and no known vulnerability records matched. The machine-readable OSV JSON is retained in the run summary.
- zizmor 1.33.1 completed the workflow security audit successfully.
- Syft, OSV-Scanner, and zizmor release binaries are version-pinned and SHA-256 verified before execution.
- `project.yml` declares no external Swift package dependencies; root `Package.resolved` is absent at the inspected application revision.
- Updated `docs/BUILD_DEPENDENCY_INVENTORY.md` and `docs/DEPENDENCY_POLICY.md` with the verified toolchain, SBOM, scan, and dependency-removal evidence.
- Tracked repository tree contains no vendored third-party source or checked-in binary frameworks/XCFrameworks. Recheck on every dependency/tree change.
- Workflow permissions remain least-privilege `contents: read`; iOS timeout is 30 minutes and supply-chain audit timeout is 20 minutes.

Open acceptance items:
- Full SPDX/CycloneDX SBOM and OSV JSON are retained as machine-readable code blocks in the GitHub Actions run summary, not as separate downloadable artifacts. This satisfies the reviewable SBOM record without introducing an artifact-upload action; separate file export is optional follow-up and is not a Stage 1 blocker.
- iOS runner label `macos-26` and audit runner label `ubuntu-24.04` are mutable hosted images; no bit-for-bit reproducibility is claimed.
- Simulator selection remains first available iPhone; a fixed simulator model/device matrix is deferred until a supported model is selected and validated.
- Independent legal review of license obligations remains open.

Stage 1 remains not fully closed until the mutable-runner, simulator-matrix, and legal-review limitations are resolved or explicitly accepted as scoped limitations. Stage 2 and subsequent implementation are already represented below; the historical approval gate is superseded by the user's standing authorization to continue the approved roadmap through P11. This does not waive stage acceptance evidence, security gates, or the prohibition on merge/release without explicit approval.

## Stage 2 — Domain and application contracts

Status: completed for the defined contract/composition acceptance gate. Verified on commit `cd177671811ba81288db8613ad44b11745e82e70`: composition root and initializer-injected `ChatRuntime` are present; deterministic mock-engine tests exercise streaming, persistence, missing completion, critical thermal rejection, and safe tool-call rejection. iOS CI run `50663721880` passed static analysis and all 108 XCTest cases with zero failures. Supply-chain run `50663721874` is still pending at the time of this update.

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

Status: the core runtime implementation is present; stage acceptance remains open until all listed conformance and integration evidence is reviewed on the current PR head.

Implemented runtime behavior:
- One active inference request per conversation, typed streaming events, task cancellation, and persistence of terminal assistant output.
- Default 120-second request deadline and at most one retry for transient failures before the first streamed event; no automatic retry after streaming begins.
- Normalized provider failures and fail-closed handling for unsupported capabilities.
- Tool execution is sequential and bounded: 15-second per-tool timeout, at most four tool rounds, 16 calls per request, eight calls per model response, and duplicate-call fingerprint prevention.
- Explicit approval gates for externally visible or destructive tool operations.

Tasks:
- Maintain one active request lifecycle per conversation.
- Preserve cancellation propagation across model and tool operations.
- Close any remaining timeout, malformed provider/tool response, and UI-responsiveness acceptance gaps with focused tests.
- Keep tool continuation bounded and sequential.

Acceptance:
- End-to-end mock conversation test including tool call and assistant continuation.
- Cancellation stops model and tool operations.
- Timeout and malformed provider/tool response tests pass.
- UI remains responsive under streaming.
- CI and tests must validate the exact candidate commit; implementation presence alone does not close the stage.

## Stage 4 — Conversation persistence and context manager

Status: SQLite is the implemented conversation persistence backend. Stage acceptance remains open until migration, interrupted-write, recovery, deletion, and archive-transfer criteria are reviewed against current tests and CI evidence.

Current implementation evidence:
- SQLite repository uses WAL, FULL synchronous durability, transactions, schema migrations, integrity checks, and controlled recovery/restore behavior.
- Conversation data and attachment metadata are persisted through the repository boundary; credentials remain in Keychain and are not stored in conversation records.
- Versioned JSON archive import/export is deterministic and bounded (64 MiB); imports are validated before mutation and replacement requires explicit consent.
- Recovery is explicit rather than automatic; a backup is validated before it can replace the primary store.
- Focused tests cover repository operations, migrations, integrity/recovery paths, archive round-trips, overwrite protection, invalid-import isolation, and write-failure behavior.

Tasks:
- Maintain SQLite as the selected persistence backend; do not reopen backend selection without new evidence and approval.
- Close any remaining migration, interrupted-write, deletion, context-budgeting, and recovery acceptance gaps.
- Keep archive schema compatibility and repository migration behavior covered by regression tests.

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
- Central RAM/storage/thermal monitoring policy, including iOS `ProcessInfo.thermalState` observation and change notifications.
- Display system thermal condition, never a fabricated Celsius reading; define user-facing states for nominal, fair, serious, and critical.
- Enforce thermal-aware scheduling: reduce optional work at fair, defer new heavy local loads at serious, and safely cancel/stop active local inference at critical; resume only after a verified recovery transition.
- KV cache and model residency policy.
- Serialize heavy local inference and coordinate tools.
- Foreground/background cancellation and cleanup behavior.

Acceptance:
- Deterministic unit tests for every thermal-state transition, policy action, cancellation, recovery, and session-state cleanup.
- Physical-iPhone tests under memory pressure, low storage, thermal changes, app backgrounding, and cancellation.
- UI reports the system thermal condition accurately and does not present unsupported temperature-in-Celsius values.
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
- Run accessibility, localization, crash, and performance hardening checks; App Store submission and StoreKit/licensing remain out of scope.
- After automated gates pass, build and validate an unsigned arm64 iOS device IPA (bundle ID, iOS minimum, platform, architecture, and bundled privacy manifest); retain the IPA, SHA-256 checksum, and build metadata as a short-lived CI artifact. Never place Apple credentials, provisioning profiles, or pairing files in CI or the repository.
- Document the approved Linux + iloader + SideStore installation path. Physical-device acceptance remains deferred to P11.
- Automate dashboard navigation to chat, provider connections, web search, and privacy; automate both nested privacy-management routes with a dedicated iOS UI-test scheme. Keep UI tests out of the default scheme used by Linux isim CI.
- Bound Simulator UI-test and install/launch steps with explicit step timeouts; retain the existing job-level timeout as an outer guard.

Acceptance:
- Automated critical journeys and Simulator smoke pass; physical-device critical journeys are explicitly deferred to P11.
- The unsigned arm64 IPA is structurally valid, contains the expected app bundle and privacy manifest, and is downloadable with a SHA-256 checksum.
- Privacy disclosures match actual data flows.
- No unresolved critical/high security or license issue.
- Non-App-Store release/install checklist and rollback plan are documented; App Store submission is not a target.

## Current implementation status

Current branch HEAD is `c79dc630f35d56ac6b2c7e0380b8837c9aa1346a` on `scaffold/ios-app`. Exact-commit Linux isim run `50957045752` (run 237) and macOS/Xcode run `50957045786` (run 452) both completed successfully.

The macOS run passed Xcode static analysis; the combined unit, dashboard, and privacy UI test invocation; bundled PrivacyInfo validation; iOS Simulator install/launch; Simulator screenshot upload; unsigned arm64 iOS device build and metadata validation; IPA packaging; and IPA artifact upload. The prior dashboard heading accessibility assertion failure was corrected in `c79dc63`; this exact-commit run is green. The Linux run passed XcodeGen/project generation, iOS app build, and targeted XCTest. These results are GitHub-hosted CI evidence, not physical-device acceptance.

The run produced:
- `ios-simulator-screenshot`, artifact ID `17505686973`, 671,272 bytes; expires 2026-12-29 02:58:01 UTC.
- `ios-device-ipa-unsigned`, artifact ID `17505398941`, 781,136 bytes; expires 2026-12-29 02:59:28 UTC. The downloaded artifact ZIP and inner IPA both passed ZIP integrity checks. The IPA SHA-256 is `79fb312b7864207acc4dfc725e4c3b182acbc8ef136d247d04182536cf9e7639`; its portable `SHA256SUMS` entry matches. Independent inspection verified bundle ID `com.no1xo.SwiftUICloudDev`, minimum iOS `17.0`, iPhoneOS platform, arm64 Mach-O executable, bundled `PrivacyInfo.xcprivacy`, and absence of an embedded provisioning profile.

The diagnostics implementation is session-memory-only, not persistent JSONL storage: `DiagnosticLogStore` holds an allowlisted `DiagnosticEvent` collection in memory, capped at 200 entries and 256 KiB. JSONL is generated only on demand for sharing; no diagnostics file is written to persistent storage. The UI discloses that records are cleared when the app closes. Targeted tests cover session isolation, clear, JSONL export, and the 200-entry bound. This is temporary event logging, not crash reporting or complete automatic tracing.

The application has foundational provider, credential, attachment, tool-contract, and search components, plus an initial ChatRuntime/composition-root implementation; the runtime is not yet production-complete. Full Stage 3 acceptance remains open. Real GGUF/MLX inference adapters, a complete conversation persistence/context manager, an MCP client, and a production-ready authenticated local server remain undelivered. P9 remains open for the remaining UI/accessibility/localization/privacy/legal acceptance work. Physical-device acceptance and iOS 27 runtime compatibility remain unverified until P11.

### CI execution optimization (2026-12-22)

The dedicated iOS UI-test scheme now includes both the unit-test target and dashboard/privacy UI-test target. The macOS workflow runs them in one `xcodebuild test` invocation with parallel testing disabled, retaining the full unit/UI coverage and the existing static-analysis, privacy-manifest, Simulator launch, and screenshot-artifact gates. The default `SwiftUICloudDev` scheme remains unit-test-only so Linux isim CI does not acquire the UI-test target. This reduces duplicate Xcode test invocation/build orchestration; it does not reduce GitHub macOS runner queue time. Exact-commit correctness is verified by macOS/Xcode run `50957045786`, which passed the combined unit/dashboard/privacy test step. No runner-queue or wall-clock speedup is claimed.


### Unsigned IPA verification and CI hardening (2026-12-22)

Exact macOS/Xcode run `50957045786` on `c79dc63` completed successfully, including combined unit/dashboard/privacy UI tests, Simulator smoke, unsigned arm64 device build, IPA packaging, and artifact upload. Downloaded artifact `17505398941` (781,136 bytes; expires 2026-12-29 02:59:28 UTC) was independently inspected. The artifact ZIP and inner IPA both pass integrity checks. The IPA SHA-256 is `79fb312b7864207acc4dfc725e4c3b182acbc8ef136d247d04182536cf9e7639`; the bundled `SHA256SUMS` uses the portable relative filename and matches the IPA bytes. The app bundle has ID `com.no1xo.SwiftUICloudDev`, minimum iOS `17.0`, iPhoneOS platform, arm64 Mach-O executable, and `PrivacyInfo.xcprivacy`; no embedded provisioning profile is present. The device-build timeout and failure-diagnostics workflow steps are included in the successful run. Physical iPhone installation, real-world journeys, and iOS 27 runtime compatibility remain P11 validation, not completed acceptance.

### Temporary in-app diagnostics (2026-12-22)

Verified on exact branch commit `c79dc630f35d56ac6b2c7e0380b8837c9aa1346a` by macOS/Xcode CI run `50957045786`:
- Dashboard route to a local diagnostics screen.
- `DiagnosticLogStore` keeps only allowlisted event codes in session memory; the collection is capped at 200 entries and 256 KiB.
- JSONL is generated on demand for system sharing. No diagnostics file is written to persistent storage, and the in-memory entries disappear when the app process ends.
- Chat content, credentials, endpoint URLs, request/response bodies, arbitrary error strings, and full error descriptions are excluded by the closed event enum.
- Targeted unit tests cover session isolation, clearing, JSONL export, and the 200-entry limit.
- Scope limitation: this is temporary event logging, not crash reporting or complete automatic capture of every error. Physical-device behavior remains subject to P11.


### Token-inspired workspace UI direction (2026-12-22)

- Approved direction: adopt a cohesive workspace-oriented visual hierarchy inspired by Token while preserving the existing cloud-provider product scope, security approval flows, SQLite/Keychain architecture, and iOS 17 deployment target.
- First bounded UI slice: chat history entry point, searchable local conversation list, current-conversation indication, and one-tap new conversation from the history sheet. Search is over existing persisted conversation titles; no pinning metadata or schema migration is introduced in this slice.
- Acceptance: history sheet opens from chat, accessible search control is present, new-chat action remains available, persisted summaries load from the existing repository, and exact-commit macOS UI/unit CI passes.
- Follow-on: adaptive iPhone/iPad workspace navigation, chat header/composer visual refinement, consistent provider/settings/privacy presentation, and accessibility/Dynamic Type review. No Token-only local inference, voice, Lens, or image-generation features are in scope.
