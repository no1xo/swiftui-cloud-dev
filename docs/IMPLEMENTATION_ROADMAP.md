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


## PR #3 merge and remaining Web Search UI-test correction — 2026-12-29

- PR #3 merged into `main` at `f1c1ba0aa5a7faa69023c8563bcb7dfe2f2e9427` (PR head `5671e42bde1378a29d29fee34ceb6303c6e32a2a`). Its exact-head checks completed successfully, including Simulator UI tests, Release IPA, static analysis, Linux `isim`, and SBOM/security.
- Post-merge `main` push run `52556103827`: Simulator test products built successfully; Release unsigned arm64 IPA, static analysis, Linux iOS compatibility, and supply-chain audit passed. Simulator XCTest completed with 285 passed, 2 skipped, and 1 failed (288 total). Artifact `18162412641` contains the exported result summary, test tree, and `.xcresult` bundle.
- The Chat composer accessibility test now passes. The sole failure is `DashboardNavigationUITests/testDashboardOpensWebSearch`; the failure tree identifies `DashboardNavigationUITests.swift:323`, the shared `openDashboardRoute` assertion querying `app.navigationBars[expectedTitle]`. The Web Search test still called that helper, so it retained the compact `NavigationSplitView` navigation-bar accessibility assumption that the Chat test had already removed.
- Bounded follow-up branch: `fix/web-search-compact-navigation-test`, commit `7249cba53870a8305f678381e48c80ca7f3a01f3`. The Web Search test now taps its dashboard route and asserts the unique `webSearch.settingsForm` destination directly; it does not rely on a navigation-bar node. No production behavior was changed.
- This follow-up is not yet validated. Run all required GitHub-hosted checks on its exact PR head. Do not claim the Simulator suite is green until the full XCTest and smoke-launch steps pass. Physical-device/human acceptance remains deferred to P11.


## PR #4 XCTest finding and correction — 2026-12-30

- PR #4 exact-head iOS CI run `52564661684` passed static analysis and the unsigned Release arm64 IPA job; the complete Simulator run executed 270 unit tests (2 skipped, 0 failures) and 18 UI tests (17 passed, 1 failed). Linux iOS Compatibility CI and Supply Chain Security passed.
- The only failure was `DashboardNavigationUITests.testDashboardOpensWebSearch` at line 171: XCTest could not find the SwiftUI `Form` container carrying `webSearch.settingsForm`. This is a test-query assumption, not evidence that navigation failed: the same run's `testWebSearchSettingsRemainAccessibleAtAccessibilityDynamicType` successfully queried the endpoint field and exercised the settings screen.
- Corrected the UI test to verify the destination through its identifiable endpoint text field and enabled switch, rather than requiring the Form container itself to appear in the accessibility tree. No production app behavior changed.
- Re-run the full affected GitHub-hosted validation on the new exact PR head. Merge remains blocked until every required check passes on that head; do not skip tests or merge on the previous failing result.

## PR #4 follow-up diagnosis — dashboard Web Search transition — 2026-12-30

- PR #4 head `d9b7839aad5b79b489da1bc5c683371d30801d84` completed all workflows. Linux iOS Compatibility and Supply Chain Security passed; iOS Static Analysis and unsigned Release arm64 IPA passed. The full Simulator suite failed only in `DashboardNavigationUITests.testDashboardOpensWebSearch`.
- Exported XCTest summary: 285 passed, 2 skipped, 1 failed (288 total). All 270 unit tests passed (2 skipped); 17 of 18 UI tests passed. The failing assertion was line 169: `webSearch.endpointURL` did not appear after XCTest tapped `dashboard.webSearch`. The Web Search Dynamic Type settings test passed on the same run.
- The test trace confirms the dashboard button was found and tapped, but the endpoint field never appeared within 10 seconds. This is not the earlier Form-container-only failure; the dashboard-to-Web-Search transition itself remains unverified. Do not claim the failure is merely an accessibility-query issue or that production navigation is correct.
- The next bounded test revision centers the dashboard row before tapping (to avoid a partially visible List row receiving an ineffective tap), explicitly waits for the Web Search navigation destination, and includes the accessibility hierarchy in any destination-transition failure. This is a test-diagnostic/stability change; it does not alter production navigation behavior.
- Re-run all required GitHub-hosted workflows on the exact new PR head. Merge remains blocked until every required check, including the full Simulator XCTest and smoke-launch steps, passes on that head.

## PR #4 Simulator boot watchdog correction — 2026-12-30

- Exact PR head `3d61c0f80756b7c13ac31530af8e2006533d93ee`: Linux iOS Compatibility CI passed; Supply Chain Security passed; iOS Static Analysis and unsigned arm64 Release/IPA passed.
- iOS CI run `52634511901` failed only in the Simulator job's `Select and boot iPhone simulator` step. The log records exit code 124 after `xcrun simctl boot` ran under the watchdog's default 180-second inactivity threshold. Simulator test-product build, XCTest execution, and smoke launch were skipped; no UI test result can be inferred from this run.
- Root cause: the workflow wrapped Simulator boot and bootstatus commands with `idle_watchdog.py` defaults (180 seconds), even though legitimate simulator initialization can remain quiet longer. The step's existing GitHub timeout is 10 minutes.
- Corrected both `xcrun simctl boot` and `xcrun simctl bootstatus` invocations to use a 600-second watchdog, matching the existing 10-minute step boundary. No application code, tests, or required validation was removed or skipped.
- Re-run the complete required workflow set on the new exact PR head. Merge remains blocked until Simulator XCTest and smoke launch, as well as all other required checks, succeed on that same head.


## CI test-efficiency correction — 2026-12-30

- Exact PR head `9a14750f8ca81300915482c051e12954cb62dfbf`, iOS CI run `52635442703`: Simulator XCTest wall time was 699.6 seconds (11m 39.6s), with 269 passed, 17 failed, and 2 skipped across 288 cases.
- Breakdown: 270 unit tests (268 passed, 2 skipped, zero failures) and 18 UI tests (1 passed, 17 failed). UI failures clustered around compact `NavigationSplitView` navigation-bar assertions and a shared tap helper that moved already-visible controls while attempting to center them. This failure pattern does not establish 17 independent application defects.
- Keep the complete unit suite mandatory. Consolidate four overlapping UI launches into their existing route/behavior tests, reducing UI cases from 18 to 14 while retaining their distinct assertions: Chat entry screenshot, provider/diagnostics summaries, and configuration expand/collapse remain covered.
- Replace navigation-bar title assertions with unique destination accessibility controls. The tap helper now taps immediately when a control is hittable and scrolls only when the target is outside the viewport.
- Keep simulator test parallelism disabled for stability; do not skip unit tests or required workflows. Export XCTest wall time in the job summary and use artifact compression level 1 to reduce failure-diagnostic upload CPU overhead.
- This correction awaits exact-head macOS Simulator validation. Do not describe the UI routes or complete architecture as validated until all 14 UI tests, all unit tests, simulator smoke launch, and every other required check pass.


## PR #4 Simulator XCTest diagnosis and scroll/expectation correction — 2026-12-30

- Exact PR head `e10ccd2018a3bb760fee9770d558cd6992208991`, iOS CI run `52641309017`: Release unsigned arm64 device build and IPA packaging passed; static analysis passed. Linux iOS Compatibility CI run `52641309071` and Supply Chain Security run `52641309026` passed.
- Simulator suite completed 270 unit tests (2 skipped, 0 failures) and 14 UI tests (10 passed, 4 failed). The Simulator boot and test-product build succeeded; smoke launch was not run because XCTest failed. Failure artifact `ios-test-results`, artifact `18195604505`.
- One UI failure is an XCTest test defect: `testEmptyChatOffersDirectAccessToConnectionConfiguration` waited on the same `XCTNSPredicateExpectation` instance twice, triggering XCTest's “expectations can only be waited on once” API violation. The initial collapsed-state label assertion was also absent after consolidation.
- Two privacy-route failures and the Dynamic Type Web Search failure share a scroll-discovery defect in the UI-test helper, not a demonstrated production navigation failure. Failure hierarchies show the destination screens loaded, while their long SwiftUI List/Form content was exposed as a `CollectionView`; the helper only recognized tables and scroll views and did not scroll that collection view to reveal controls below the viewport.
- Bounded correction: recognize `app.collectionViews` as a scroll container in both existence and hittability helpers; require destination controls to become reachable before asserting route success; use the same scrolling contract for the Web Search endpoint reached from privacy; recreate predicate expectations for each wait; restore the initial collapsed-state assertion. No production runtime code or mandatory unit tests are changed or removed.
- Re-run all required GitHub-hosted checks on the exact new PR head. The Simulator smoke launch and all 14 UI tests must pass before the app's UI navigation is considered validated. Do not merge on this failed head.
