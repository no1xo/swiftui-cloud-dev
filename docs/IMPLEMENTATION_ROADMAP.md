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

`main` is the repository's canonical default branch; active application development and validation remain on `scaffold/ios-app`. Existing [PR #1](https://github.com/no1xo/swiftui-cloud-dev/pull/1) tracks that branch, but its existence is not merge authorization. Do not merge, modify `main`, release, or submit without explicit user approval. The latest `scaffold/ios-app` head is the candidate revision for validation; earlier branch commits and CI runs are historical evidence, not substitutes for current-head checks.

### Implemented application capabilities

- SwiftUI iOS 17+ application with a modular-monolith structure, domain/application boundaries, and centralized composition root.
- OpenAI-compatible Chat Completions transport with SSE streaming, cancellation, bounded retries, normalized errors, and provider/model capability checks.
- ChatRuntime request lifecycle and bounded sequential tool orchestration, including per-request deadlines, tool timeouts, call/round limits, duplicate-call prevention, and approval gates.
- SQLite conversation persistence with transactions, WAL, migrations, integrity checks, and explicit recovery/restore behavior.
- Versioned JSON archive import/export with bounded size, deterministic export, validation before mutation, and explicit replacement consent.
- Keychain-backed credentials; persisted provider metadata stores credential references rather than raw API keys.
- Optional user-configured HTTP JSON search, attachments, privacy controls, and bounded in-memory diagnostics.

### Not implemented / deferred

- Native Gemini and Claude adapters.
- On-device GGUF/llama.cpp or MLX inference.
- MCP client.
- Production-ready authenticated local/LAN API server.
- StoreKit, paid licensing/activation, paid Apple signing, or App Store submission.
- Physical-device and human acceptance before P11.

### Current validation policy

The authorized integration candidate is `scaffold/ios-app`. Until a PR is explicitly authorized and created, exact-commit GitHub Actions push runs on this branch are the validation record; PR checks become authoritative only when an approved PR exists. Never change `main`, create a PR, merge, or release without explicit approval.

Select CI by both changed paths and semantic risk. Path filters are an execution optimization, not the sole classifier; review the actual behavior and dependency impact of each change.

- **iOS CI:** required for SwiftUI/app code, UI tests, XcodeGen/project configuration, build settings, iOS release packaging, and iOS-specific CI scripts.
- **Linux Core CI:** required for portable domain/application/service contracts, core runtime behavior, SwiftPM package changes, and their core regression tests.
- **Linux iOS Compatibility CI (`isim`):** required for iOS application or test changes, XcodeGen/project-generation changes, and Linux compatibility/toolchain changes. `isim` is a Linux-hosted compatibility build/test toolchain; it is not an iOS Simulator and does not replace native Xcode/iOS Simulator validation.
- **Live OpenAI-compatible Integration:** required for provider adapters, model-runtime/API transport, tool-call protocol integration, and the associated live-integration contract.
- **Supply Chain Security:** required for dependency manifests/lockfiles, build-tool pins, workflow/action changes, dependency policy/inventory, and security/supply-chain controls.
- **Cross-cutting architecture, security, dependency, or release changes:** run every workflow whose risk domain is affected; use the full five-workflow set when the change spans all domains or is a release/final-regression milestone.

Run independent applicable workflows in parallel. Do not rerun successful workflows that are unrelated to a fix; after remediation, rerun the failed and otherwise affected checks on the new exact commit. Documentation-only changes do not require application CI unless they change build, dependency, security, or validation behavior. Workflow/script changes must trigger the relevant workflow and supply-chain review. Required PR/branch-protection and release checks must never be bypassed or silently skipped.

All CI must use GitHub-hosted runners; the self-hosted runner remains disabled. A change or stage is not verified until its applicable exact-commit checks finish successfully. Full release validation is reserved for release/final acceptance milestones, not routine UI-only commits.

Physical-device acceptance, real-world journeys, App Store submission, penetration testing, and legal review are not claimed as complete. P11 remains the final physical-device and human-validation stage.


## Latest candidate validation update — 2026-12-30

Application-source revision `29c067b081c363e47424d21d8e745136425d7663` (`scaffold/ios-app`) was validated by two workflows. The branch tip subsequently advanced to documentation-only commit `726d345f993d85eb754f091b9547dc047e0cdac8`, which changed no app, test, workflow, or dependency files; per this roadmap's documentation-only policy, no application CI rerun was required:

- Linux iOS Compatibility CI (`isim`) run `52621164605`: **success**. The Linux compatibility app build and targeted XCTest suite passed. This is not an iOS Simulator run.
- iOS CI run `52621164612`: **failure**. Static analysis job `162835774948` and unsigned Release arm64 device build/IPA job `162835774973` passed. Simulator unit/UI job `162835774605` built the test products, booted the iPhone 17 Pro Simulator, and executed 289 tests: 285 passed, 2 failed, and 2 were skipped. Simulator smoke launch/screenshot steps were skipped because the test step failed.

The retained test-result artifact (`ios-test-results`, artifact ID `18188158342`) was inspected. It identifies two UI-test failures, not a simulator boot or compile failure:
1. `testDashboardAndPrivacyNavigationRemainAccessibleAtAccessibilityDynamicType`: provider-management navigation was not reachable at the largest accessibility text size.
2. `testDashboardOpensWebSearch`: the destination did not expose the unique `webSearch.endpointURL` field to the test.

These results establish failing accessibility/navigation assertions; they do not yet establish whether each cause is an application accessibility defect, a lazy-view/test synchronization issue, or both. The three successful checks above must not be generalized to full iOS CI success. No Linux Core, live integration, or Supply Chain workflow was triggered for this exact source commit, so prior runs in those domains are historical only.

The UI failures remain open and must be corrected and revalidated on a new exact commit before the automated iOS UI gate is called verified. Merge remains blocked until the required checks pass on one exact candidate head.


## Latest P9 accessibility UI-test update — 2026-12-30

The bounded UI-test stabilization change is implemented in commit `71475f38e904acc67546ec35336233a924b84ae7` on `scaffold/ios-app`. Only `Tests/SwiftUICloudDevUITests/DashboardNavigationUITests.swift` changed. The Web Search dashboard journey now waits for the selected detail navigation title before looking for the endpoint field. The largest-Dynamic-Type privacy navigation assertions now check both the explicit identifier and the visible accessible label, use a bounded 20-step scroll, and retain the accessibility hierarchy on failure.

Prior exact-source evidence remains unchanged: iOS CI run `52621164612` failed the Simulator UI suite (285 passed, 2 failed, 2 skipped of 289); static analysis job `162835774948` and unsigned IPA job `162835774973` passed. isim run `52621164605` passed. These runs validate source SHA `29c067b081c363e47424d21d8e745136425d7663`, not the new test commit.

For `71475f38e904acc67546ec35336233a924b84ae7`, no push workflow run or combined status was returned. The iOS and isim workflows include the authorized branch and `Tests/**` path filters, but the available GitHub connector has no workflow-dispatch POST action; rerunning an earlier failed job would test the wrong SHA. No local/self-hosted run, credential, repository setting, workflow change, or PR action was used to bypass this. The objective is **IMPLEMENTED — AWAITING VERIFICATION**, not VERIFIED. Exact-commit GitHub-hosted iOS Simulator and isim checks remain required.
