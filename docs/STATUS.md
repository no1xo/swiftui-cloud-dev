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
