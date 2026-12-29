# STATUS

Snapshot: 2026-12-29
Default branch: `main`
Integration PR: [#1 — scaffold/ios-app → main](https://github.com/no1xo/swiftui-cloud-dev/pull/1)
Current main: `4f84750dc385291df3aaf1da58f0b666c65d3d07` (merge commit for PR #1).

## Integration PR #1 — merged and validated

- PR #1 (`scaffold/ios-app` → `main`) merged successfully on 2026-12-29.
- Exact PR head validated before merge: `b97bf84cb2409557d1fae6a9f453755029f8957a`; base before merge: `086aa19714870ca453fc10f8e0c6f303f4ab1a1f`.
- All five required GitHub-hosted PR workflows completed successfully on that exact head: iOS CI, Linux Core CI, Linux iOS Compatibility CI (isim), Live OpenAI-compatible Integration, and Supply Chain Security.
- iOS CI passed Static Analysis, complete Unit + UI test suites on iPhone 17 Pro Simulator, Simulator smoke launch/screenshot, Release arm64 device build, unsigned IPA packaging, and artifact uploads.
- Retained CI artifacts on the successful iOS run: `ios-simulator-screenshot` (artifact 18146869708) and `ios-device-ipa-unsigned` (artifact 18144439398). The IPA was built and packaged unsigned; no physical-device installation is claimed.
- Timeout refinement validated by this successful run: Simulator job 60 minutes, complete XCTest step 25 minutes, output/CPU inactivity watchdog 600 seconds unchanged.
- The PR checks establish validation of the exact PR head. No separate post-merge `push` workflow run was observed for the merge commit; do not imply that such a run occurred.
- Physical-device and human acceptance remain deferred to P11. Automated Simulator and CI evidence must not be described as physical-device validation.

## Merge gate

- PR #1's approved merge gate is satisfied and the PR is closed as merged.
- Future changes must use a new branch and pull request; do not commit directly to `main`.
- No unit, UI, static-analysis, device-build, Linux compatibility, integration, or supply-chain check may be skipped to force a future merge.

## Post-merge acceptance audit

- Stage 3 automated acceptance is closed on the exact PR #1 head validated by iOS CI run `52523623578`. The test suite contains focused coverage for ChatRuntime/tool continuation, approvals, cancellation, request/tool deadlines, malformed provider/tool responses, and MainActor streaming responsiveness. This is automated Simulator/CI evidence only.
- Stage 4 remains open. SQLite migration v1/v2/v3, transactional rollback, recovery, deletion, archive import/export, attachment BLOB cascade deletion, and legacy migration have focused tests.
- Verified Stage 4 gap: context-window metadata exists as optional `ModelEndpoint.contextWindow` / `InferenceCapabilities.contextWindowTokens`, but it is not passed into `SendMessageCommand` or enforced by `ChatRuntime`. The runtime sends complete stored history; `testRuntimePassesCompleteSQLiteConversationHistoryWithoutMessageCountCap` proves this behavior.
- SQLite interrupted-write evidence: `testFailedMessageInsertRollsBackConversationRow` injects a duplicate message primary-key failure after the conversation row is inserted, then verifies the transaction leaves no partial conversation and `integrityCheck()` remains true. A process-kill crash test is not present; the existing mid-transaction fault injection covers the current rollback acceptance criterion, while process-kill testing remains optional hardening.
- `docs/CONTEXT_BUDGETING.md` records the safe design boundary and initial open-source tokenizer review. No dependency or heuristic estimator was adopted: arbitrary OpenAI-compatible model IDs do not establish tokenizer identity, and multimodal accounting needs model/provider-specific evidence.
- Do not advance Stage 4 to complete or claim context-budget protection until exact model/tokenizer mappings, context-window propagation, request-only history projection, multimodal accounting, and interruption recovery are validated.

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
