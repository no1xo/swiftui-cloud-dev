# SwiftUI Cloud Development

A SwiftUI iOS application for local and cloud-hosted language models, with a unified chat experience and an OpenAI-compatible local API server.

## Development model

- **GitHub** — source control and project history.
- **GitHub Codespaces** — cloud editing environment.
- **GitHub Actions (macOS)** — Xcode builds, simulator builds, and XCTest.
- **XcodeGen** — reproducible Xcode project generation.

Linux environments cannot compile iOS/SwiftUI targets. iOS builds and simulator tests run on macOS with Xcode.

## Current architecture

- Local model formats: GGUF and MLX.
- Cloud provider types: OpenAI, Google Gemini, Anthropic Claude, and configurable OpenAI-compatible endpoints.
- Multiple independent connection profiles per provider.
- Model endpoints are associated with a specific connection and API protocol.
- Credentials are represented in application data only by Keychain references; raw API keys must not be persisted in domain models or logs.
- Routing policies: manual, cheapest, preferred, and fallback.
- Usage records and per-model pricing profiles for token and cost accounting.

OpenAI-compatible endpoints are not assumed to support every OpenAI API feature. Each model endpoint declares its API protocol and supported capabilities. Native provider protocols remain available where compatibility layers are incomplete or unsuitable.

## Repository structure

```text
.
├── .devcontainer/
├── .github/workflows/
├── App/
│   └── Domain/
├── Tests/
├── project.yml
└── README.md
```

## Verification

GitHub Actions builds the iOS app and runs XCTest on a macOS runner. A successful simulator build does not replace testing on physical iPhone hardware.

## Development constraints

- Work proceeds in small stages with explicit test criteria.
- Do not claim a provider integration is operational until real API requests and error paths are implemented and tested.
- Do not store raw provider credentials in Codable models, logs, or chat history.
- Keep local inference and cloud inference distinct in routing, privacy disclosure, and usage accounting.

## License

**Proprietary — All Rights Reserved.** This repository is public for development and CI purposes; it is not an open-source release. No permission is granted to use, copy, modify, redistribute, sublicense, or commercially exploit this software, except for the limited rights GitHub's Terms of Service expressly grant to users of public repositories. See [LICENSE](LICENSE).

Third-party dependencies, models, model weights, and other externally licensed materials remain subject to their respective licences.
