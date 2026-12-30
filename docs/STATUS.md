# STATUS

Snapshot: 2026-12-29
Default branch: `main`
Integration PR: [#1 — merged into main](https://github.com/no1xo/swiftui-cloud-dev/pull/1)
Current candidate: the latest PR #1 head SHA (treat the PR head, not an earlier branch commit, as authoritative).

## Merge gate

- The user explicitly authorized promotion of `scaffold/ios-app` into `main`.
- Merge only when every current-head GitHub-hosted PR validation workflow is green.
- No unit, UI, static-analysis, device-build, Linux compatibility, integration, or supply-chain check may be skipped to force a merge.
- Physical-device and human acceptance remain deferred to P11; automated Simulator and CI evidence must not be described as physical-device validation.

## Latest candidate CI (2026-12-29)

- Candidate head before timeout/diagnostic update: `7cb2741cdb2a53db227540b65f089e6f07927d10`.
- Linux Core, Linux iOS Compatibility (isim), Supply Chain Security, and Live OpenAI-compatible Integration passed on that exact head.
- iOS Release arm64 build/unsigned IPA and Static Analysis passed.
- The iPhone 17 Pro Simulator unit/UI test command failed; simulator smoke and screenshot steps were skipped. The `.xcresult` failure artifact was captured (about 101 MB). GitHub job-log retrieval returned BlobNotFound, so the exact failing test/root cause is not yet asserted.
- CI timeout refinement: Simulator test job reduced from 75 to 60 minutes; complete XCTest step reduced from 30 to 25 minutes. The 600-second output/CPU inactivity watchdog is deliberately unchanged to avoid killing legitimate quiet simulator/test activity.
- A best-effort `xcresulttool` JSON summary/test-tree export step was added so the next exact-head run exposes actionable failure details in the job summary and artifact.
- PR #1 was subsequently merged only after all required workflows passed on its exact head. See the post-merge Simulator regression record below.

## Current implementation

- SwiftUI iOS 17+ application with a modular-monolith structure and a centralized composition root.
- OpenAI-compatible Chat Completions adapter with SSE streaming, bounded request lifecycle, cancellation, normalized errors, and provider/model capability checks.
- ChatRuntime enforces one active request per conversation, a 120-second request deadline, at most one transient retry before the first streamed event, a 15-second tool timeout, bounded tool rounds/call counts, duplicate-call prevention, and terminal response persistence.
- SQLite conversation persistence uses transactions, WAL, migrations, integrity checks, and explicit recovery/restore behavior. Versioned archive import/export is bounded and validated before mutation.
- Keychain-backed credential storage; provider metadata stores credential references rather than raw API keys.
- Optional user-configured HTTP JSON search and bounded tool calling with approval gates.
- Attachments, privacy controls, and bounded in-memory diagnostics are implemented.

## Explicitly not implemented / out of scope

- Native Gemini or Claude adapters.
- On-device GGUF/llama.cpp or MLX inference runtime.
- MCP client.
- Production-ready local/LAN API server.
- StoreKit, paid licensing/activation, paid Apple signing, or App Store submission.
- Physical-device acceptance before P11.

## CI evidence and interpretation

- The latest pre-fix iOS CI baseline was run `52378775710` on commit `7b1723d`: static analysis, unit tests, and dashboard/chat UI tests passed; the settings-accessibility UI shard failed on a navigation-bar assertion, and the unsigned Release device build was terminated after 180 seconds without compiler output by the idle watchdog.
- PR #1 corrects the UI test to assert destination controls and raises only the Release build's inactivity threshold to 600 seconds while retaining the 12-minute step timeout.
- Linux iOS Compatibility CI run `52388493503` completed successfully on the application/test source after the UI-test correction.
- Supply-chain/SBOM audit run `52388635705` completed successfully on PR #1's initial candidate head.
- The PR #1 checks page is the source of truth for validation after subsequent commits. The merge gate is not satisfied until all checks on its latest head are green.

## Repository governance

- `main` is the canonical default branch.
- Pull requests to `main` run the iOS, Linux core, Linux iOS compatibility, live OpenAI-compatible integration (when relevant paths change), and supply-chain workflows.
- Push workflows also cover `main` and the integration branch during the transition.
- Proprietary All Rights Reserved license is present at the repository root. Third-party materials remain subject to their own licenses.
- Keep this status, roadmap, handoff, commit history, and CI evidence synchronized. Do not claim a phase is complete without exact-commit evidence.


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
