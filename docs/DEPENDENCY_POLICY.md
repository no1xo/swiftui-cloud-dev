# Dependency Policy

Status: mandatory engineering policy for future changes.

## 1. Objective

Minimize third-party dependencies and, where practical, keep the app's required runtime dependency set at zero beyond the Apple platform and Swift toolchain. Zero total dependency risk is impossible: the app still depends on iOS, Xcode/Swift, Apple frameworks, build tooling, and any selected inference engine.

A dependency is not accepted merely because it is popular or convenient.

## 2. Dependency classes

### Class A — preferred platform capabilities
Use Swift Standard Library and Apple SDK frameworks already available for the deployment target, including Foundation/URLSession, SwiftUI, Security/Keychain, CryptoKit, OSLog, FileManager, XCTest, and system persistence APIs where appropriate.

These are platform dependencies, not third-party SPM packages. Verify API availability against the iOS deployment target.

### Class B — explicitly justified optional engine dependencies
GGUF and MLX inference may require native engine code and transitive components. Keep each backend isolated behind the app-owned InferenceEngine protocol. A backend must be optional at build/configuration level where feasible and must not infect shared domain/application APIs.

Before adoption, record:
- Exact repository and source revision.
- Direct and transitive dependency inventory.
- License and redistribution obligations, including model/runtime notices.
- Supported architectures and minimum OS/toolchain.
- Binary/source provenance and integrity hash where applicable.
- Known vulnerabilities and maintenance activity.
- Build reproducibility and physical-device performance evidence.
- Removal/replacement path.

Do not assume llama.cpp and MLX have equivalent licensing, formats, or runtime behavior; review each separately at the selected revision.

### Class C — normally prohibited
No third-party dependency without an approved written exception for:
- Networking/HTTP clients (use URLSession).
- JSON encoding/decoding (use Codable).
- Agent/orchestration frameworks.
- Dependency-injection containers.
- General workflow/DAG engines.
- Logging/analytics SDKs.
- General-purpose persistence wrappers/ORMs.
- Utility packages that duplicate small, stable platform functionality.

A new dependency must demonstrate material capability or security benefit that cannot reasonably be provided by platform APIs or a small maintained adapter.

## 3. Approval record

Every proposed dependency requires a short decision record containing:
1. Problem and why platform APIs are insufficient.
2. Alternatives considered, including no dependency.
3. Exact version/revision and immutable source identity.
4. License and transitive license review.
5. Security and maintenance assessment.
6. Binary size, performance, privacy, and platform impact.
7. Test plan, update owner, rollback and removal plan.

No dependency may be added before this record is reviewed. A dependency must never be introduced solely to reduce a small amount of local code.

## 4. Version and source pinning

- Commit `Package.resolved` whenever Swift Package Manager resolution is used.
- Prefer exact versions or immutable commit revisions for application dependencies.
- Do not use floating branches or unbounded version ranges for release dependencies.
- Pin binary artifacts by immutable version and checksum; verify checksums in CI.
- Record the resolved dependency graph as a CI artifact or reviewable report.
- Update one dependency at a time in a dedicated change with a diff of the resolved graph.
- Do not auto-merge dependency update bots.
- Preserve the previous known-good lockfile/revision for rollback.
- Review breaking changes and release notes before updating.

## 5. CI/build supply-chain controls

The current workflow uses a floating macOS image label, selects the installed Xcode at `/Applications/Xcode.app`, installs XcodeGen without a version pin, and references checkout with the mutable major tag `actions/checkout@v4`. These are build-environment reproducibility risks even though the app target currently has no declared external SPM runtime packages.

Required hardening:
- Pin GitHub Actions to reviewed full commit SHAs; retain human-readable version comments.
- Pin XcodeGen to a reviewed version and verify its provenance/checksum where available.
- Record and validate the Xcode/Swift version used for release builds.
- Use a controlled runner image/version policy and schedule deliberate runner-image updates.
- Keep workflow permissions least-privilege.
- Run dependency/license/security scans when dependency manifests or lockfiles change.
- Generate and review an inventory/SBOM for release builds when supported by the toolchain.
- Never allow dependency updates to bypass build, static analysis, tests, and review.

CI hardening is a separate implementation change; do not claim it is already applied merely because this policy documents it.

## 6. Security and maintenance response

For a disclosed vulnerability:
1. Identify whether the affected component/version is in the resolved graph and shipped artifact.
2. Determine reachable code paths and impact.
3. Pin a fixed revision or disable/remove the affected optional adapter.
4. Run regression and integration tests.
5. Record the decision and shipped version.

If an upstream project is abandoned, do not blindly update or fork. Evaluate a maintained upstream, a narrow internal fork with ownership, replacement, or removal. Internal forks require an owner, patch tracking, license compliance, and a documented rebase plan.

## 7. Runtime isolation rules

- No third-party SDK types in Domain, Application, or Presentation contracts.
- No provider-specific SDK required to use another provider.
- No local inference engine required to use cloud providers.
- No MCP/search service required for basic chat.
- Optional adapters fail closed and expose bounded, user-readable errors.
- Secrets are never stored in source, configuration files, logs, or UserDefaults.

## 8. Current inventory at policy adoption

Verified from the current project specification and workflow:
- `project.yml` declares the app and test targets and does not declare external Swift package dependencies.
- The app uses Apple SDK frameworks and system APIs.
- `.github/workflows/ios-ci.yml` installs XcodeGen through Homebrew without an explicit version and uses `actions/checkout@v4`.
- The workflow targets `macos-26` and selects the runner's installed Xcode, so exact toolchain reproducibility is not currently guaranteed.

This inventory is a point-in-time observation. Recheck manifests, lockfiles, binary frameworks, workflow actions, and transitive dependencies before every release.

## 9. Enforcement

A pull request/change introducing a dependency without its approval record is not acceptable. A release is blocked if dependency resolution is unreviewed, a required checksum fails, a license obligation is unresolved, or a critical/high vulnerability has no documented disposition.
