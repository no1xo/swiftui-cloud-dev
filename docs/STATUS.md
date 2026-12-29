# STATUS

Snapshot: 2026-12-30
Default branch: `main`
Active development branch: `scaffold/ios-app`
Existing integration PR: [#1 — scaffold/ios-app → main](https://github.com/no1xo/swiftui-cloud-dev/pull/1)
Latest application-source revision with CI evidence: `29c067b081c363e47424d21d8e745136425d7663`
Latest branch commit: documentation-only reconciliation (`726d345f993d85eb754f091b9547dc047e0cdac8`); it changes no application, test, workflow, or dependency files.

## Authority and merge gate

- `main` remains the canonical default branch; application development and validation take place on `scaffold/ios-app`.
- PR #1 already exists and tracks the integration branch. Its existence does **not** authorize merging.
- No merge, change to `main`, release, App Store submission, force-push, or destructive repository action is authorized by this status update.
- Merge remains blocked until all required checks pass on one exact current candidate head and the user explicitly authorizes the merge.
- Physical-device and human acceptance remain deferred to P11. Simulator and hosted CI evidence must never be described as physical-device validation.

## Latest exact-commit validation

Application-source commit validated: `29c067b081c363e47424d21d8e745136425d7663`

The current branch tip additionally contains documentation-only reconciliation commit `726d345f993d85eb754f091b9547dc047e0cdac8`. No application, test, workflow, or dependency files changed in that commit; therefore the source validation results below apply unchanged, and the roadmap's documentation-only CI policy does not require app workflows for it.

| Workflow / job | Run or job ID | Result |
|---|---:|---|
| Linux iOS Compatibility CI (`isim`) | run `52621164605` | **Success** — Linux compatibility app build and targeted XCTest passed |
| iOS CI — Static analysis | job `162835774948`, run `52621164612` | **Success** |
| iOS CI — unsigned Release arm64 device build / IPA | job `162835774973`, run `52621164612` | **Success** |
| iOS CI — iPhone 17 Pro Simulator Unit/UI | job `162835774605`, run `52621164612` | **Failure** — 285 passed, 2 failed, 2 skipped out of 289 |

The Simulator test-result artifact `ios-test-results` (artifact ID `18188158342`) was inspected. The two failing tests are:

1. `testDashboardAndPrivacyNavigationRemainAccessibleAtAccessibilityDynamicType` — provider-management navigation was not reachable at the largest accessibility text size.
2. `testDashboardOpensWebSearch` — the Web Search destination did not expose the unique `webSearch.endpointURL` field to the UI test.

The test-product build and Simulator boot succeeded. Simulator smoke launch/screenshot steps were skipped after XCTest failed. These failures identify broken test assertions/acceptance outcomes; their underlying cause (application accessibility/navigation behavior versus test synchronization/lazy-view discovery) is not yet established. Treat both as open.

No Linux Core, Live OpenAI-compatible Integration, or Supply Chain Security workflow ran on this exact commit. Results from earlier commits are historical and do not establish those checks for this candidate.

## Current implementation

- SwiftUI iOS 17+ application using a modular-monolith architecture and centralized composition root.
- OpenAI-compatible Chat Completions adapter with SSE streaming, cancellation, bounded retries, normalized errors, and positive provider/model capability checks.
- Injected ChatRuntime with one active request per conversation, a 120-second request deadline, at most one transient retry before the first streamed event, a 15-second tool timeout, bounded tool rounds/call counts, duplicate-call prevention, and terminal response persistence.
- SQLite conversation persistence behind the repository boundary, using transactions, WAL, migrations, integrity checks, and explicit recovery/restore behavior.
- Bounded, versioned JSON archive import/export validated before mutation.
- Keychain-backed credentials; provider metadata stores opaque credential references rather than raw API keys.
- Optional user-configured HTTP JSON Search, bounded tool calling with approval gates, attachments, privacy controls, and bounded in-memory diagnostics.

## Not implemented / deferred

- Native Gemini and Claude adapters.
- On-device GGUF/llama.cpp and MLX inference runtimes.
- MCP client.
- Authenticated local/LAN API server.
- StoreKit, paid licensing/activation, paid signing, and App Store submission.
- Physical-device and human acceptance before P11.

## CI policy

- Select workflows by changed paths **and** semantic risk, as defined in `docs/IMPLEMENTATION_ROADMAP.md`; path filters are an optimization, not the sole classifier.
- iOS CI validates native Xcode build, static analysis, Simulator XCTest, Simulator smoke, and unsigned device packaging.
- Linux Core validates portable SwiftPM/domain/application behavior.
- Linux iOS Compatibility (`isim`) is a Linux-hosted compatibility build/test toolchain. It is **not** an iOS Simulator and cannot establish native iOS runtime or UI behavior.
- Live OpenAI-compatible Integration validates the provider transport/tool-call integration boundary.
- Supply Chain Security validates dependency, build-tool, workflow, and supply-chain controls.
- Documentation-only changes do not require application CI unless they alter build, dependency, security, or validation behavior.
- Use GitHub-hosted runners only. The self-hosted runner remains disabled. Do not skip required checks or claim verification without exact-commit evidence.

## Repository governance

- Proprietary All Rights Reserved license and copyright/permission notice remain in force; third-party materials retain their own licenses.
- Keep this status, roadmap, architecture, persistence decision, handoff, commit history, and CI evidence synchronized.
- Do not mark a roadmap stage complete solely because implementation code exists; its stated acceptance evidence must also be satisfied.
