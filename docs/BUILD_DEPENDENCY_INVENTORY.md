# Build and Dependency Inventory

Snapshot date: 2026-12-20
Application repository: `no1xo/swiftui-cloud-dev`
Application branch/revision inspected: `scaffold/ios-app` / `6189ceab547501ff886902f6c453bac47b7f86ec`

## Scope and interpretation

This is a point-in-time source/build dependency inventory and CI-generated SBOM record. It does not enumerate Apple SDK internals, hosted-runner image contents, or every dependency of GitHub-hosted infrastructure. SPDX and CycloneDX JSON are generated and validated during each supply-chain CI run; the full SBOM files currently remain in the ephemeral runner workspace and are not retained as downloadable artifacts. The workflow summary retains the package list and component counts.

## Application runtime and source tree

| Item | Finding |
|---|---|
| Application manifest | `project.yml` |
| Declared external Swift packages | None |
| Root `Package.resolved` | Absent at inspected revision |
| Vendored third-party source tree | No vendored dependency directory found in the inspected repository tree |
| Checked-in binary frameworks / XCFrameworks | None found in the inspected repository tree |
| Application runtime dependency policy | Apple SDK/platform APIs and Swift; optional inference engines require separate approval |
| Runtime third-party SDK inventory | No third-party runtime package declared by the project manifest |

The repository tree inspection covered all tracked paths at the inspected commit. This is a source-control inventory, not a scan of generated build products or files introduced outside Git.

## CI/build tools

| Component | Pinned identity | Role | License / integrity |
|---|---|---|---|
| XcodeGen | 2.49.1; source tag resolves to commit `9a5e725b6f576216344d5d8f90e3ecab26672501` | Generate Xcode project | MIT; release archive SHA-256 verified by CI |
| Syft | 1.58.0; source commit `0849d9ac0695f61ecbfa508ae7371db90d35ddea` | Generate SPDX/CycloneDX SBOM | Apache-2.0; Linux amd64 archive SHA-256 verified by CI |
| OSV-Scanner | 2.8.0; source commit `5c1b03db0f3b2748c69987dccbe5b360ed0135f7` | Scan resolved dependency graph for known advisories | Apache-2.0; Linux amd64 binary SHA-256 verified by CI |
| zizmor | 1.33.1; source commit `0af0be985a4cae71ecfaa64ef574a94b35dc722a` | Static security audit of GitHub Actions workflows | MIT; Linux amd64 archive SHA-256 verified by CI |
| GitHub Actions `uses:` dependencies | None in current workflows | Checkout and workflow execution | Checkout uses native Git; no external Action repository is invoked |

XcodeGen release asset used by iOS CI:

- URL: https://github.com/yonaskolb/XcodeGen/releases/download/2.49.1/xcodegen.zip
- SHA-256: `85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b`
- GitHub release asset digest reports the same SHA-256.
- GitHub release metadata reports `immutable: false`; the pinned source commit and independently checked archive digest reduce, but do not eliminate, upstream release-channel risk.

Supply-chain audit tool assets:

- Syft 1.58.0 Linux amd64: SHA-256 `8bf6b1b9f1cd0b9eaca595f8f4b45f5d2815850a5b0f78d31fac0023772d24e8`. GitHub release metadata reports the release as immutable.
- OSV-Scanner 2.8.0 Linux amd64: SHA-256 `8ef2f8645e489d8801cfa658c6e7baca2a51e8972170a09e80bedd4ccb768494`. GitHub release metadata reports `immutable: false`; the binary is pinned by SHA-256.
- zizmor 1.33.1 Linux amd64: SHA-256 `3e6a301c7a820a2501915f5a9de8c0486da82bdec7965f068477538a98743d43`. GitHub release metadata reports the release as immutable.

Current workflows no longer invoke `actions/checkout` or `actions/upload-artifact`. Repository checkout uses the runner's Git binary and the workflow's read-only `GITHUB_TOKEN`; the token is scoped to the checkout step and credentials are not persisted. This avoids introducing the JavaScript runtime dependency graphs of those Actions into the workflow.

## XcodeGen 2.49.1 resolved package pins

The following 11 package pins were read from the `Package.resolved` file at XcodeGen source commit `9a5e725b6f576216344d5d8f90e3ecab26672501`. They belong to the build-time XcodeGen toolchain; they are not declared by this application's `project.yml` and are not app runtime dependencies.

| Package | Version | Resolved revision | License identified at pinned tag |
|---|---:|---|---|
| AEXML | 4.7.4 | `d2083adcf4d1383c858f5d3d0f24256459d3f59a` | MIT |
| ArtifactBundleGen | 0.0.9 | `03c813a6a0708451c40603c407201c9d64bcd3cd` | MIT |
| JSONUtilities | 4.3.0 | `9b5a95553a0598a59477b33286e394999c5bd382` | MIT |
| PathKit | 1.0.1 | `3bfd2737b700b9a36565a8c94f4ad2b050a5e574` | BSD-2-Clause-style |
| Rainbow | 4.0.1 | `e0dada9cd44e3fa7ec3b867e49a8ddbf543e3df3` | MIT |
| Spectre | 0.10.1 | `26cc5e9ae0947092c7139ef7ba612e34646086c7` | BSD-2-Clause-style |
| SwiftCLI | 6.0.3 | `2e949055d9797c1a6bddcda0e58dada16cc8e970` | MIT |
| Version | 2.0.0 | `a94b48f36763c05629fc102837398505032dead9` | Apache-2.0 |
| xcode-project-format | 0.1.0 | `c132630aabf40f6d6c3f7bb004595d2e5a28ea42` | Apache-2.0 |
| XcodeProj | 9.17.8 | `a97494b14b5ba3184b48c050d034c7534356e0ae` | MIT |
| Yams | 5.0.1 | `01835dc202670b5bb90d07f3eae41867e9ed29f6` | MIT |

License identification was performed by reading each package's license file at its resolved version/tag. This is a license-type inventory, not a legal opinion. Preserve applicable copyright/license notices when redistributing covered source or binaries.

## CI toolchain and runner policy

iOS CI:

- Runner label: `macos-26` (mutable hosted image; not an immutable runner image).
- Successful run: `50660189545`.
- Actual runner image: `macos-26-arm64`, version `20261215.0569.1`.
- Required Xcode: 26.6, build 17F113; Swift 6.3.3.
- Static analysis passed; XCTest executed 88 tests with zero failures.
- The workflow selects the first available iPhone simulator at runtime. This is not a fixed simulator model matrix.

Supply-chain CI:

- Runner label: `ubuntu-24.04` (mutable hosted image).
- Successful run: `50659821918`.
- Actual runner image: Ubuntu 24.04.5 LTS, image version `20261129.29.1`, x86_64.
- Tool downloads are pinned by version and SHA-256; no external GitHub Action is used.

## SBOM and security scan results

Verified on branch `scaffold/ios-app`, workflow commit `31138868881eb74b2e43aa60902ae81c0af1844b`:

- Syft generated SPDX JSON and CycloneDX JSON from XcodeGen 2.49.1's immutable source commit lockfile.
- Each SBOM contains 12 entries: the XcodeGen root plus its 11 resolved package pins.
- OSV-Scanner 2.8.0 scanned the Swift `Package.resolved` lockfile and returned exit code 0: packages were found and no known vulnerability/advisory records matched.
- zizmor 1.33.1 completed its GitHub Actions workflow security audit successfully.
- Full SBOM JSON and OSV result JSON are generated in the CI runner workspace but are not currently retained after the job. The workflow summary records the component list and counts. Retention without introducing an additional artifact-upload dependency remains open.

The OSV result covers the 11 XcodeGen package pins only. It does not scan Apple SDK internals, the hosted runner image, or the Syft/OSV-Scanner/zizmor binaries' own transitive build dependencies. Those tool binaries are separately version-pinned and SHA-256 verified.

## Remaining gaps

- Persist the full SPDX/CycloneDX SBOM and OSV JSON reports in an auditable location without reintroducing an unreviewed upload dependency.
- Independent legal review of license obligations.
- Immutable hosted runner images or bit-for-bit reproducible build evidence.
- A fixed simulator model/device matrix.
- Physical-device validation and the later-stage application security/release checks.

Do not interpret the absence of application SPM dependencies as absence of build-tool dependencies. Re-run this inventory whenever `project.yml`, workflow files, XcodeGen, package manifests/lockfiles, vendored source, binary artifacts, or runner/tool versions change.
