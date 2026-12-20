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

- Commit Package.resolved whenever Swift Package Manager resolution is used.
- Prefer exact versions or immutable commit revisions for application dependencies.
- Do not use floating branches or unbounded version ranges for release dependencies.
- Pin binary artifacts by immutable version and checksum; verify checksums in CI.
- Record the resolved dependency graph as a CI artifact or reviewable report.
- Update one dependency at a time in a dedicated change with a diff of the resolved graph.
- Do not auto-merge dependency update bots.
- Preserve the previous known-good lockfile/revision for rollback.
- Review breaking changes and release notes before updating.

## 5. CI/build supply-chain controls

Verified on 2026-12-20, branch `scaffold/ios-app`, commit `6189ceab547501ff886902f6c453bac47b7f86ec`:

- Current workflows invoke no third-party GitHub Actions through `uses:`. Repository checkout is performed with the runner's native Git binary and a read-only `GITHUB_TOKEN` scoped to that step; credentials are not persisted.
- XcodeGen 2.49.1 is installed from its release archive and checked against SHA-256 `85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b`. The installer preserves the executable and SettingPresets resources and verifies the reported version.
- Syft 1.58.0, OSV-Scanner 2.8.0, and zizmor 1.33.1 are downloaded as pinned release assets and verified against fixed SHA-256 digests before execution.
- Syft generates SPDX JSON and CycloneDX JSON from the XcodeGen 2.49.1 Package.resolved lockfile. Each output contains 12 entries: the XcodeGen root and 11 resolved package pins.
- OSV-Scanner scans the 11 resolved XcodeGen packages and returned exit code 0 (packages found; no known vulnerability records matched).
- zizmor completed the GitHub Actions workflow security audit successfully.
- iOS CI requires Xcode 26.6, build 17F113; the successful run reported Swift 6.3.3, passed static analysis, and executed 88 XCTest cases with zero failures.
- Workflow permissions are limited to `contents: read`; iOS job timeout is 30 minutes and supply-chain audit timeout is 20 minutes.

Runner/toolchain policy:
- iOS runner label is `macos-26`, a mutable hosted image. The successful run used `macos-26-arm64` image version `20261215.0569.1`.
- Supply-chain runner label is `ubuntu-24.04`, also mutable. The successful run used Ubuntu 24.04.5 LTS image version `20261129.29.1`.
- Record runner image version, OS version/build, architecture, Xcode version/build, and Swift version from release-validation runs.
- Change required Xcode/Swift versions only in a reviewed workflow change. Validate the new toolchain on a dedicated branch before updating the required versions.
- Review hosted runner image release notes and rerun the full CI suite after image drift or Xcode updates.
- Do not describe the hosted build as bit-for-bit reproducible while runner images are selected by mutable labels.
- CI currently selects the first available iPhone simulator at runtime. The chosen simulator identifier is logged; this is not a fixed simulator model matrix.

Remaining controls:
- The point-in-time inventory is maintained in `docs/BUILD_DEPENDENCY_INVENTORY.md`.
- XcodeGen 2.49.1 source/tag, MIT license, release asset checksum, and license files for all 11 resolved pins were inspected and recorded.
- Full SPDX JSON, CycloneDX JSON, and OSV result JSON are embedded as machine-readable code blocks in the GitHub Actions run summary. They are retained with the run without adding an artifact-upload action, but are not separate downloadable files.
- The current repository tree contains no vendored third-party source or checked-in binary frameworks/XCFrameworks. Recheck this on every release and when the tree changes.
- The simulator policy decision is documented: keep the current first-available-iPhone selection until a supported fixed device matrix is established and verified against the required Xcode runner.
- Never allow dependency updates to bypass build, static analysis, tests, SBOM generation, vulnerability scanning, and review.

The current project specification declares no external Swift package dependencies. A root-level Package.resolved file was not present at the inspected branch revision. This is not a claim that Apple SDK internals, hosted runner images, or every toolchain transitive dependency have been exhaustively inventoried.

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

## 8. Current inventory at 2026-12-20

Verified on branch `scaffold/ios-app`:
- `project.yml` declares the iOS app and unit-test targets and no external Swift package dependencies.
- Root `Package.resolved` is absent at this revision.
- The app target uses Apple SDK/platform APIs; no third-party Swift runtime package is declared in the project specification.
- XcodeGen 2.49.1 is a build-time project-generation tool, not an app runtime dependency. Its release archive checksum is verified in CI.
- No third-party GitHub Action is invoked by the current workflows; native Git replaces checkout and no artifact-upload action is used.
- CI generated SPDX and CycloneDX SBOMs with 12 entries each and OSV-Scanner reported no known vulnerabilities in the XcodeGen package graph.
- zizmor workflow audit passed.
- Successful iOS CI run `50660189545` used runner image `macos-26-arm64` version `20261215.0569.1`, Xcode 26.6 build 17F113, and Swift 6.3.3; static analysis passed and 88 tests passed with zero failures.
- Successful supply-chain audit run `50660189519` used Ubuntu 24.04.5 LTS image `20261129.29.1`.

Not yet evidenced:
- Separate downloadable artifact files for the SPDX/CycloneDX SBOM and OSV JSON; the full machine-readable documents are already retained in the Actions run summary.
- A fixed simulator model/device matrix.
- Bit-for-bit reproducibility across hosted runner image revisions.
- Exhaustive vulnerability scanning of Apple SDKs, hosted-runner image contents, and the scanner binaries' own transitive build dependencies.
- Independent legal review of license obligations.

This inventory is a point-in-time observation. Recheck manifests, lockfiles, binary frameworks, vendored code, workflow files, and transitive dependencies before every release.

## 9. Enforcement

A pull request/change introducing a dependency without its approval record is not acceptable. A release is blocked if dependency resolution is unreviewed, a required checksum fails, a license obligation is unresolved, or a critical/high vulnerability has no documented disposition.
