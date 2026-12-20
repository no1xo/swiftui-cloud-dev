# Build and Dependency Inventory

Snapshot date: 2026-12-20
Application repository: `no1xo/swiftui-cloud-dev`
Application branch/revision inspected: `scaffold/ios-app` / `38ca1f2dac959700c311eaafbf3b960e32738943`

## Scope and interpretation

This is a reviewable source/build dependency inventory, not a generated SPDX or CycloneDX SBOM. It records the application manifest, checked-in workflow, the pinned XcodeGen release and the complete resolved pin list present in XcodeGen 2.49.1's own `Package.resolved`. It does not claim to enumerate Apple SDK internals, hosted-runner image contents, or every dependency of GitHub-hosted infrastructure.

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
| `actions/checkout` | `3d3c42e5aac5ba805825da76410c181273ba90b1` (workflow comment: v7.0.1) | Checkout | MIT; pinned by full commit SHA |
| XcodeGen | 2.49.1; source tag resolves to commit `9a5e725b6f576216344d5d8f90e3ecab26672501` | Generate Xcode project | MIT; release asset SHA-256 verified by CI |

XcodeGen release asset used by CI:

- URL: https://github.com/yonaskolb/XcodeGen/releases/download/2.49.1/xcodegen.zip
- SHA-256: `85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b`
- GitHub release asset digest reports the same SHA-256.
- GitHub release metadata reports `immutable: false`; therefore the tag/release is not represented as GitHub immutable. The pinned source commit and independently checked archive digest reduce, but do not eliminate, upstream release-channel risk.

## XcodeGen 2.49.1 resolved package pins

The following 11 package pins were read from the `Package.resolved` file at XcodeGen tag 2.49.1. They belong to the build-time XcodeGen toolchain; they are not declared by this application's `project.yml` and are not app runtime dependencies.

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

## CI toolchain and simulator policy

- Runner label: `macos-26` (mutable hosted image; not an immutable runner image).
- Required Xcode: 26.6, build 17F113.
- Successful run `50657748416` validated the toolchain and passed the workflow.
- The workflow currently chooses the first available iPhone simulator from the runner's device list. This is intentionally recorded as a non-fixed simulator selection; no model matrix is claimed.
- The successful workflow log and test output should be retained as run-specific evidence. A fixed device matrix should be introduced only after selecting a supported simulator model and validating its availability on the pinned Xcode toolchain.

## Security and SBOM status

Completed in this snapshot:
- Application manifest and tracked repository tree inventory.
- CI workflow action pin review.
- XcodeGen release source/tag, archive digest, and MIT license review.
- XcodeGen's 11 resolved package identities, versions, revisions, and license types recorded.

Not completed:
- A machine-generated SPDX/CycloneDX SBOM.
- Automated vulnerability/advisory scanning of XcodeGen's resolved package graph and GitHub Actions dependencies.
- Independent legal review of license obligations.
- Immutable hosted runner image or bit-for-bit reproducible build evidence.
- A fixed simulator model/device matrix.

Do not interpret the absence of an application SPM dependency as absence of build-tool dependencies. Re-run this inventory whenever `project.yml`, workflow actions, XcodeGen, package manifests/lockfiles, vendored source, or binary artifacts change.
