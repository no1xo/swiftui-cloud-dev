# Implementation Roadmap

Status: staged delivery plan. A roadmap item is not implemented until its code, tests, and acceptance evidence exist.

## Working rules

- Work on a dedicated feature/fix branch from `main`; merge only through a PR after every required exact-head GitHub-hosted check passes and the user has authorized the merge.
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

The canonical target is `main`. Promotion of the maintained application from `scaffold/ios-app` is tracked by [PR #1](https://github.com/no1xo/swiftui-cloud-dev/pull/1). The PR's latest head SHA is the only candidate revision for merge decisions; earlier branch commits and CI runs are historical evidence, not substitutes for current-head checks.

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

The PR #1 checks page is the authoritative, live record for the latest candidate. The PR runs the GitHub-hosted iOS CI, Linux Core CI, Linux iOS Compatibility CI (isim), supply-chain audit, and live OpenAI-compatible integration when relevant paths change. Push validation also covers `main` and the integration branch during the transition.

A previous iOS CI baseline (run `52378775710`, commit `7b1723d`) passed static analysis, unit tests, and dashboard/chat UI tests but failed the settings-accessibility UI shard because a test asserted a navigation-bar element that is not exposed in that compact navigation layout. Its Release device build was terminated after 180 seconds without compiler output by the idle watchdog. PR #1 replaces the brittle navigation-bar assertion with destination-control checks and raises the Release build's inactivity threshold to 600 seconds while retaining the 12-minute step timeout.

Earlier Linux compatibility and supply-chain successes are retained as historical evidence only. They do not waive the requirement that every required workflow pass on the latest PR head before merge. No tests are skipped to satisfy the merge gate.

Physical-device acceptance, real-world journeys, App Store submission, penetration testing, and legal review are not claimed as complete. P11 remains the final physical-device and human-validation stage.


## Latest candidate validation update — 2026-12-29

PR #1 candidate `7cb2741cdb2a53db227540b65f089e6f07927d10` passed Linux Core, isim compatibility, supply-chain, live OpenAI-compatible integration, iOS static analysis, and unsigned Release arm64 IPA validation. The iPhone 17 Pro Simulator complete Unit/UI test command failed; the smoke launch/screenshot steps were skipped. The failure artifact (`.xcresult`, approximately 101 MB) was retained, but GitHub job-log retrieval returned BlobNotFound, so no specific failing test or root cause is claimed yet.

The next CI revision reduces the Simulator test job timeout from 75 to 60 minutes and the complete Unit/UI test step from 30 to 25 minutes. The 600-second output/CPU inactivity watchdog remains unchanged because it detects inactivity rather than total elapsed time. An always-run `xcresulttool` summary/test-tree export is added to surface the exact failed test and diagnostic message in the next run. Merge remains blocked until all required workflows pass on one exact PR head.


## Post-merge Simulator UI regression — 2026-12-29

- PR #1 was merged as `4f84750dc385291df3aaf1da58f0b666c65d3d07` after all required PR-head workflows passed. The merge commit is now the `main` baseline.
- Post-merge validation: Linux Core, Linux iOS Compatibility, Supply Chain Security, Live OpenAI-compatible Integration, iOS Static Analysis, and unsigned arm64 IPA packaging passed on the merge commit. The Simulator XCTest run `52528979969` exposed two UI-test failures; do not describe post-merge iOS CI as green.
- Retained failure artifact: `ios-test-results` (artifact `18150192869`, 106,508,741 bytes). Exported `.xcresult` summary: 288 tests, 284 passed, 2 skipped, 2 failed.
- Exact failures: `DashboardNavigationUITests/testChatComposerExposesAccessibleNativeControls` failed at the shared navigation-bar assertion (`DashboardNavigationUITests.swift:308`); `testDashboardOpensWebSearch` failed because its endpoint field was not hittable after scrolling the first global table. The Web Search Dynamic Type accessibility test passed.
- Bounded corrective branch: `fix/post-merge-ui-test-regressions`. The Chat test now identifies the destination by its message-composer control instead of depending on the compact `NavigationSplitView` navigation-bar node. The Web Search form now has a stable accessibility identifier; the test waits for the actual destination and scrolls that identified form rather than an unrelated first table.
- These are test/accessibility-query corrections, not a claim that production behavior is defective. They are implemented but not yet validated. Run all applicable GitHub-hosted CI on the PR head; do not skip tests. Keep physical-device acceptance deferred to P11.


## PR #3 follow-up — XCTest target compile correction — 2026-12-29

- First PR #3 CI run on `7e028f2ee23ef2cf6932c65d868c4b08aede4087`: Linux `isim`, SBOM/security, static analysis, and Release/unsigned IPA passed. Simulator job failed during `xcodebuild build-for-testing`; XCTest execution did not start and no `.xcresult` was produced. The aggregate iOS validation check consequently failed.
- Source inspection identified a deterministic compile-time mismatch: `testDashboardOpensWebSearch` called `scrollUntilHittable(_:in:)`, but only the one-argument helper existed. The intended overload insertion had not been applied to the source file. Added the missing container-scoped overload to the UI test target on the same fix branch.
- Follow-up commit: `84b3e938b944a1e63018ff5aee9c82c743aa19b9`. This addresses the test-target compile mismatch only; no claim is made that Simulator tests now pass. Await a fresh exact-head CI run, then inspect the exported XCTest summary and failures.


## PR #3 diagnostic follow-up — 2026-12-29

- PR #3 head `7e028f2ee23ef2cf6932c65d868c4b08aede4087` passed Supply Chain Security, isim compatibility, static analysis, and Release unsigned arm64 IPA validation. Its Simulator `build-for-testing` step failed with Xcode exit code 65 before creating an `.xcresult` bundle.
- The failed job log exposed no compiler diagnostic and the workflow did not retain a dedicated build log. Do not infer a source-level compiler defect from exit code 65 alone.
- Added `tee` capture for the complete `build-for-testing` output and included `ios-test-products-build.log` in the failure artifact. This is diagnostic-only; all tests remain mandatory.
- Re-run on the updated PR head and use the captured compiler output or result bundle to determine the next action.


## Simulator runner initialization failure — 2026-12-29

- On PR #3 head `89b6eb0b51bb67d7aa54f10e8d7a38f64bce29ec`, Simulator test-product compilation completed successfully. The XCTest invocation then failed before UI test execution because the UI test runner could not initialize: `Timed out waiting for AX loaded notification`.
- Exported result summary: 268 passed, 2 skipped, 1 failed runner-initialization error (271 total). The 268 passed tests are the unit-test suite; the UI-test bundle did not initialize, so neither of the two previously observed UI regressions has yet been revalidated by this attempt.
- Failure artifact: `ios-test-results`, artifact `18155917385` (66,801,166 bytes). Both `SwiftUICloudDev-TestSummary.json` and `SwiftUICloudDev-TestCases.json` were exported successfully. No source-level compiler error was observed; test product build passed.
- The iOS workflow retry attempt ran only the Simulator job; Release IPA and Static Analysis jobs were cancelled by the job-only rerun and remain unverified for this attempt. Linux iOS Compatibility and Supply Chain Security passed on the same PR head.
- Next: rerun the complete required workflow set on an exact PR head to distinguish a transient XCTest/Simulator accessibility startup failure from a reproducible runner issue. Do not change application code based on this infrastructure-level failure alone, and do not merge until every required check passes on the same head.


## Web Search UI test follow-up — 2026-12-30

- PR #3 was merged as `f1c1ba0aa5a7faa69023c8563bcb7dfe2f2e9427`; this merge is now the `main` baseline. Its post-merge iOS CI run `52556103827` passed Simulator boot, test-product build, Static Analysis, and Release IPA packaging, but the complete XCTest step failed.
- The retained artifact `ios-test-results` (artifact `18162412641`) reports 285 passed, 2 skipped, 1 failed (288 total). The Chat composer regression is resolved in this run. The only remaining failure is `DashboardNavigationUITests/testDashboardOpensWebSearch()`, with `DashboardNavigationUITests.swift:323: XCTAssertTrue failed`.
- Root cause is the test's call to `openDashboardRoute(... expectedTitle: "Web araması")`, which asserts a compact `NavigationSplitView` navigation-bar accessibility node before checking the actual Web Search form. This assertion is not a reliable destination signal on iPhone. The test already has a stable form identifier, `webSearch.settingsForm`.
- A narrow fix is staged on `fix/web-search-ui-test-navigation`: tap the dashboard route directly and wait for the identified settings form, then validate its endpoint and enable controls. No production settings behavior was changed.
- The fix has not yet been validated. Require all applicable GitHub-hosted checks on the exact PR head before considering merge; do not skip tests or infer a green iOS CI from the passing build/static-analysis jobs.


## PR #5 test assertion refinement — 2026-12-30

- PR #5 first CI run `52755541403` passed SBOM/dependency security, isim compatibility, iOS Static Analysis, Release arm64 build, and unsigned IPA packaging. Simulator test-product build also passed.
- The complete XCTest run still reported 285 passed, 2 skipped, 1 failed (288 total). The failure moved from the compact navigation-bar assertion to `XCTAssertTrue failed - The Web Search settings form must be present.` This shows the `Form` accessibility wrapper itself is not a reliable query target; it does not establish that the Web Search destination failed to open.
- Refined the PR #5 UI test to avoid asserting the `Form` wrapper. After tapping the dashboard route, it now waits for the destination-specific `webSearch.endpointURL` text field and `webSearch.enabled` control. This validates the actual user-facing controls without depending on a container node or navigation-bar title.
- The refined assertion has not yet been validated. Re-run all required GitHub-hosted checks on the updated PR head; no test is skipped and no merge is permitted until the exact-head checks are green.


## Simulator bootstatus retry — 2026-12-30

- The next PR #5 run on head `969dc38837bb2003a720b0cdb094a6193eb0d888` did not reach XCTest: the `Select and boot iPhone simulator` step exited 124 while waiting in `xcrun simctl bootstatus "$SIMULATOR_UDID" -b`. No test result bundle was produced; this is an infrastructure/boot-stage failure, not evidence about the revised UI assertions.
- The workflow now retries the bootstatus wait up to three times, records each attempt and simulator state in `simulator-bootstatus.log`, and includes that log in failure artifacts. This is bounded recovery/diagnostics; test coverage and required jobs are unchanged.
- The Web Search UI test assertion refinement is also present on this branch but remains unvalidated because this run did not execute tests. Require a complete successful CI run on the latest exact PR head before merge.


## PR #5 scroll-aware Web Search assertion — 2026-12-30

- Exact PR #5 head `3f81cda77c6a34cc0445a3b92a7242a92e4da920` completed XCTest: 285 passed, 2 skipped, 1 failed (288 total). The only failure was `DashboardNavigationUITests/testDashboardOpensWebSearch()`: the endpoint TextField was not present in the initial accessibility query after the destination opened.
- The test log confirms the dashboard route was tapped and the Web Search navigation title and enable switch were found. The endpoint field became discoverable in the existing Dynamic Type test only after `scrollUntilHittable` scrolled the SwiftUI Form. This is a test-query/viewport issue; no production defect is established.
- The next narrow test-only correction reuses the existing Form-aware `scrollUntilHittable` helper for both the enable switch and endpoint field in the regular-size navigation test. No production code or test coverage is removed; no test is skipped.
- Validation is pending on the next exact PR head. Keep PR #5 unmerged until all required GitHub-hosted workflows pass on that head.


## PR #5 Web Search navigation readiness correction — 2026-12-30

- Exact PR #5 head `8b0bc60fca47813191af6a7094386ac41f295ca1`, iOS CI run `52771944228`: XCTest completed with 285 passed, 2 skipped, 1 failed (288 total). The only failure was `DashboardNavigationUITests/testDashboardOpensWebSearch()` at line 172: the enable switch was not discoverable/hittable.
- Job logs show the dashboard route tap succeeded, but this test queried the destination controls immediately and did not wait for the navigation transition. The existing Dynamic Type Web Search test calls `openDashboardRoute`, which waits for the destination navigation bar before querying the same controls, and that test passed.
- The next test-only correction makes the regular-size test use the same `openDashboardRoute` readiness wait before its scroll-aware control assertions. No production code, test coverage, or skip configuration changes.
- Validation is pending on the new exact PR head. Keep PR #5 unmerged until every required GitHub-hosted check passes on that head.
