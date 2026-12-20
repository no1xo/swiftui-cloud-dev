# SwiftUI Cloud Development

A cloud-first development workspace for an iOS application built with Swift and SwiftUI.

## Development model

- **GitHub** — source control, review, and project history.
- **GitHub Codespaces** — Linux-based cloud workspace for editing Swift source and running platform-independent Swift Package Manager checks.
- **GitHub Actions (macOS)** — Xcode, iOS SDK, simulator builds, and XCTest execution.
- **Swift Package Manager** — dependency and test management.
- **XcodeGen** — reproducible generation of the Xcode project from a checked-in project specification.

> Linux environments cannot compile or run iOS/SwiftUI application targets. iOS builds and simulator tests must run on a macOS runner with Xcode.

## Planned repository structure

```text
.
├── .devcontainer/       # Codespaces development environment
├── .github/workflows/   # macOS build and test automation
├── App/                 # SwiftUI application source
├── Tests/               # Automated tests
├── project.yml          # XcodeGen project definition
└── README.md
```

The structure will be introduced in small, verifiable steps. Application-specific features will not be assumed; they will be added after the product requirements are defined.

## Build and test

The iOS application build will be performed by GitHub Actions on a macOS runner using Xcode. The exact Xcode version and simulator destination will be pinned in the workflow and adjusted deliberately when required.

## Current status

- [x] Private GitHub repository created.
- [ ] Project scaffold and XcodeGen specification.
- [ ] Codespaces configuration.
- [ ] macOS build and XCTest workflow.
- [ ] First successful CI run.
- [ ] Application requirements and SwiftUI feature implementation.

## Requirements

- A GitHub account with access to this repository.
- GitHub Codespaces availability for cloud editing.
- GitHub Actions macOS runner quota for iOS builds.
- Apple Developer membership is not required for unsigned simulator builds; device distribution and App Store release have separate signing requirements.
