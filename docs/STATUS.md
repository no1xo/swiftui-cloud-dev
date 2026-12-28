# STATUS

Snapshot: 2026-12-29
Default branch: `main`
Integration PR: [#1 — scaffold/ios-app → main](https://github.com/no1xo/swiftui-cloud-dev/pull/1)
Current candidate: the latest PR #1 head SHA (treat the PR head, not an earlier branch commit, as authoritative).

## Merge gate

- The user explicitly authorized promotion of `scaffold/ios-app` into `main`.
- Merge only when every current-head GitHub-hosted PR validation workflow is green.
- No unit, UI, static-analysis, device-build, Linux compatibility, integration, or supply-chain check may be skipped to force a merge.
- Physical-device and human acceptance remain deferred to P11; automated Simulator and CI evidence must not be described as physical-device validation.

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
