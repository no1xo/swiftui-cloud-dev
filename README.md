# SwiftUI Cloud Development

SwiftUI iOS (17+) chat app for user-configured OpenAI-compatible providers.

**Working now:** streaming chat, Keychain credentials, local conversation history, attachments, optional HTTP JSON web search, privacy controls, and temporary in-memory diagnostics.
**Not implemented:** local GGUF/MLX inference, native Gemini/Claude integrations, MCP client, production-ready LAN API server. Physical-device acceptance is deferred to P11. The project is not App Store release-ready.

Canonical repository branch: `main`. Submit application changes through focused feature branches and pull requests; `scaffold/ios-app` is an integration/source branch, not the permanent development baseline.

## Build
- macOS: `xcodegen generate --spec project.yml`, then build/test with Xcode.
- Linux: `swift build && swift test` for the explicitly selected SwiftPM core/test subset only. Linux success does not establish an iOS or SwiftUI build.

## Agent entry points
- [AGENTS.md](AGENTS.md): mandatory agent rules.
- [docs/STATUS.md](docs/STATUS.md): current verified checkpoint and open gates.
- [docs/IMPLEMENTATION_ROADMAP.md](docs/IMPLEMENTATION_ROADMAP.md): authoritative phase scope and acceptance criteria.
- [docs/FINAL_ARCHITECTURE.md](docs/FINAL_ARCHITECTURE.md): architecture and layer boundaries.

Other engineering, security, privacy, dependency, and release documents are indexed from AGENTS.md and should be opened only when relevant to the task.

## License
**Proprietary — All Rights Reserved.** Public visibility does not grant permission to use, copy, modify, redistribute, sublicense, or commercially exploit this software beyond the limited rights GitHub's Terms of Service expressly grant. See [LICENSE](LICENSE). Third-party materials remain subject to their own licences.
