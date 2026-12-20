# Security and Resilience Test Plan

Status: engineering work in progress. This document is not a penetration-test certificate or a claim of App Store security approval.

## Threat model

Assets:
- Provider API credentials stored in device Keychain.
- User-selected files and their contents.
- Provider request metadata and model responses.
- Local conversation and model data.

Trust boundaries:
- The iOS app and its local storage.
- User-configured remote provider endpoints.
- Third-party provider APIs and OpenAI-compatible gateways.
- Files imported from Files/iCloud Drive or other document providers.

## Implemented defensive controls

- Provider credentials are stored in Keychain; persisted connection metadata contains only an opaque credential reference.
- Remote provider URLs require HTTPS. HTTP is permitted only for explicit loopback endpoints.
- Provider URLs reject embedded user information, query strings, fragments, control characters, and invalid ports.
- Provider API keys reject control characters and values longer than 4 KiB before Keychain writes.
- Provider model-catalog requests use an ephemeral URL session with no URL cache or cookie storage.
- Redirects are rejected so a provider API key is not forwarded to a redirect destination.
- Model-catalog response bodies larger than 5 MiB are rejected before JSON decoding. The current URLSession data(for:) call still receives the body before this post-download size check; a streaming byte cap remains a hardening task.
- Provider HTTP error bodies are not exposed in user-facing error messages.
- Imported files are read in bounded chunks; individual files are capped at 25 MiB and total message attachments at 25 MiB.
- Attachments are limited to 10 per message; filename control characters and names longer than 255 UTF-8 bytes are rejected.
- MIME types are checked against an explicit allowlist, and unknown model modality capabilities block attachment submission.

## Automated regression and stress coverage

- Hostile provider URL corpus (1,000 generated query/fragment variants plus scheme, loopback-lookalike, user-info, and control-character cases).
- API-key header-injection and excessive-length rejection.
- Redirect rejection and oversized provider response rejection.
- Attachment filename/header-injection checks.
- 1,000 hostile MIME-type inputs.
- Per-file, aggregate-message, attachment-count, empty-file, and model-capability boundary tests.
- Keychain and provider-repository lifecycle tests.

## Required validation before release

1. Run all iOS simulator unit tests and Xcode static analysis in CI.
2. Run physical-device tests on supported iPhone/iPad models, including low-storage and memory-pressure scenarios.
3. Verify Keychain access, file-provider security-scoped access, cancellation, and cleanup on physical devices.
4. Test TLS failures, DNS changes, timeouts, 3xx redirects, malformed JSON, huge responses, 4xx/5xx responses, and provider outages against controlled test servers.
5. Perform dependency and secret scanning after any dependency is introduced.
6. Conduct an independent penetration test before production release, especially for local HTTP server exposure, LAN access control, provider endpoint validation, and data deletion.
7. Review privacy disclosures and threat model whenever data flows or providers change.

## Explicit limitations

- No independent penetration test has been performed.
- No physical-device security or resource-pressure test has been performed in this environment.
- The model-catalog response limit is checked after URLSession has downloaded the response; it is not yet a streaming network-memory cap.
- The app's future local HTTP server and inference request adapters require their own authentication, request-size, concurrency, and abuse-resistance tests before exposure.
