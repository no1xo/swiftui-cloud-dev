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

Status: in progress. A first bounded runtime foundation exists, including one active request per conversation, streamed text/usage/completion events, task cancellation propagation, persistence of terminal assistant output, and fail-closed handling of tool calls. Deadlines, bounded retry, normalized provider failures, complete tool approval/execution continuation, and cancellation/timeout conformance tests remain open; do not treat this stage as complete.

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

Current implementation evidence (acceptance still open):
- File-backed archive persistence uses schema version 1, bounded archive size, validation-before-mutation, deterministic export, explicit import replacement consent, and atomic primary writes.
- Explicit last-known-good backup recovery is implemented; recovery validates the backup before replacing the primary archive and is never automatic.
- Targeted tests cover round-trip transfer, overwrite protection, invalid-import isolation, explicit replacement, backup recovery, and invalid-backup rejection.
- A regression test now exercises backup-rotation write failure and asserts that both the primary archive and repository state remain unchanged. CI validation for this latest test commit is pending.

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

The CI/toolchain baseline, machine-readable XcodeGen SBOM record, and automated dependency/workflow audits are verified. Current branch HEAD `3b86d140f316e9c59a60e77b1ab767c0bfdb6a69` passed exact macOS/Xcode run `50916123646`: static analysis, all unit tests, all five dashboard/privacy UI tests, bundled PrivacyInfo validation, Simulator install/launch, screenshot upload, unsigned generic-iOS arm64 device build, app metadata/privacy-manifest validation, IPA packaging, and IPA artifact upload all succeeded. The run produced artifact `ios-device-ipa-unsigned` (artifact ID `17487844211`, 673,682 bytes; expires 2026-12-28). Independent download inspection verified IPA ZIP integrity, Info.plist and PrivacyInfo.xcprivacy inclusion, and SHA-256 `17e14c454b941ebb5dd226f5a5054d46c9f5b82ef85ce70a60df7a60c5699513`. That inspection exposed an absolute-path defect in the original SHA256SUMS sidecar; the checksum was corrected in the locally verified distribution package, and the CI generator is being corrected to emit a portable relative filename. The follow-up CI hardening adds a 12-minute device-build step timeout and preserves Xcode build diagnostics on failure. Hosted-runner reproducibility and fixed simulator selection remain documented limitations. The application has foundational provider, credential, attachment, tool-contract, and search components, plus an initial ChatRuntime/composition-root implementation; the runtime is not yet production-complete. P9 accessibility coverage includes explicit labels/identifiers and six additional 44×44 pt targets; full Dynamic Type, iPad layout, and human VoiceOver acceptance remain open. Full Stage 3 acceptance remains open. Real GGUF/MLX inference adapters, complete conversation persistence/context management, an MCP client, and a production-ready authenticated local server remain future work, not delivered capabilities. Physical-device acceptance and iOS 27 app compatibility remain unverified until P11.



### CI execution optimization (2026-12-22)

The dedicated iOS UI-test scheme now includes both the unit-test target and dashboard/privacy UI-test target. The macOS workflow runs them in one `xcodebuild test` invocation with parallel testing disabled, retaining the full unit/UI coverage and the existing static-analysis, privacy-manifest, Simulator launch, and screenshot-artifact gates. The default `SwiftUICloudDev` scheme remains unit-test-only so Linux isim CI does not acquire the UI-test target. This reduces duplicate Xcode test invocation/build orchestration; it does not reduce GitHub macOS runner queue time. Runtime improvement and exact-commit correctness remain **awaiting macOS CI evidence**.


### Unsigned IPA verification and CI hardening (2026-12-22)

Exact macOS/Xcode run `50916123646` on `3b86d14` completed successfully, including combined unit/dashboard/privacy UI tests, Simulator smoke, unsigned arm64 device build, IPA packaging, and artifact upload. Downloaded artifact `17487844211` was independently inspected: the IPA archive is structurally valid and contains the expected app Info.plist and PrivacyInfo.xcprivacy. The IPA SHA-256 is `17e14c454b941ebb5dd226f5a5054d46c9f5b82ef85ce70a60df7a60c5699513`. Inspection found the CI checksum sidecar used an absolute runner path, making the documented Kali `sha256sum -c SHA256SUMS` fail; the distribution copy was corrected and the workflow now writes a relative IPA filename. Device build has a 12-minute step timeout and failure diagnostics artifact. IPA export is structurally validated; physical iPhone installation and iOS 27 runtime compatibility remain P11 validation, not completed acceptance.

### Temporary in-app diagnostics (2026-12-22)

Implemented on the active P9 branch, pending exact-commit CI:
- Dashboard route to a local diagnostics screen.
- Timestamped allowlisted events, bounded JSONL storage (256 KiB), latest 200 entries in UI, system-share export, and clear action.
- No arbitrary error strings or user-controlled payloads are accepted by the logging API; chat content, credentials, endpoint URLs, and request/response bodies are excluded.
- Unit tests cover persistence/reload and clear behavior.
- Scope limitation: this is temporary event logging, not crash reporting or full automatic capture of every error. Device behavior remains subject to P11.
