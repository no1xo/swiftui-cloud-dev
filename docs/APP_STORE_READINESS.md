# App Store Readiness Requirements

This document is a product and engineering acceptance baseline. Compliance work must be verified against the Apple App Review Guidelines and current App Store Connect requirements before every submission. Passing automated checks does not guarantee App Review approval.

## Product and account model

- Core local-model features must be usable without creating an account with this app.
- Provider credentials are supplied by the user and stored locally in the iOS Keychain.
- A provider API key is not represented as an Apple, OpenAI, Google, or Anthropic account sign-in.
- If first-party account creation is introduced later, in-app account deletion must be implemented before submission.
- Do not imply that consumer subscriptions (ChatGPT Plus, Gemini Advanced, Claude Pro) include API usage.

## Privacy and data handling

- Show a clear local-versus-cloud indicator for every conversation/model endpoint.
- Before sending content to a cloud provider, identify the selected provider and make the network destination clear.
- Do not send prompts, files, credentials, or usage history to analytics or telemetry by default.
- Never write API keys, authorization headers, prompt bodies, or provider responses to diagnostic logs.
- Provide controls to remove provider connections and their Keychain credentials, clear chat history, and delete locally stored imported models.
- Document what remains on-device and what is transmitted to each external AI provider.
- Provide an in-app data-flow summary covering cloud endpoint origin, local SQLite storage, Keychain credentials, configured search endpoints, archive export contents, and app-level retention behavior.
- Publish an accessible privacy policy and accurately complete App Store Connect privacy disclosures.
- Add and validate PrivacyInfo.xcprivacy; declare required-reason API use and any data collection accurately.
- Audit all third-party packages and SDKs, including privacy manifests and SDK signature requirements.

## iOS platform behavior

- Use public APIs only and support the declared iOS deployment target.
- Support IPv6-only networks.
- Request local-network, file, and other permissions only when the associated feature is invoked; provide accurate purpose strings and graceful denial paths.
- Use security-scoped file access and copy imported model data into the app container.
- Do not depend on unrestricted background execution. The local HTTP server is foreground-bound unless a specific Apple-approved background mode applies.
- The screen-awake preference must be user-controlled and must not bypass system security or claim to keep the app alive in the background.
- Monitor memory pressure, thermal state, storage, and inference cancellation; do not promise that arbitrary third-party models will run on every device.
- Avoid excessive battery drain, heat, memory pressure, and storage write amplification.

## Downloaded model assets

- Download model weights and tokenizer/configuration data as user-selected data files only.
- Never download or execute native code, scripts, plugins, or binaries that alter app functionality.
- Validate repository metadata, file sizes, checksums where available, and available storage before download.
- Use resumable downloads and atomic finalization; clean up partial files after cancellation or failure.
- Clearly identify model source, license, and any user responsibility for access to gated repositories.

## App Review experience

- Provide a reviewer-accessible path through the app without requiring the reviewer to supply personal provider credentials.
- Include a non-networked review/demo mode for navigation and settings; label sample content as sample and never represent generated sample text as live model inference.
- Keep all advertised features functional and remove placeholders before submission.
- Provide App Review notes describing model import, provider setup, cloud data flow, local server behavior, and any hardware requirements.
- Supply working support and privacy-policy URLs, accurate screenshots, age-rating answers, and complete metadata.
- Test on physical iPhone and iPad hardware in addition to simulator CI.

## Release gates

A release candidate is not ready until all applicable items are verified:

- [ ] Clean Xcode archive and App Store validation.
- [ ] Automated unit and integration tests pass.
- [ ] Physical-device smoke tests pass on supported devices and iOS versions.
- [ ] IPv6-only network test passes.
- [ ] Keychain, data deletion, file protection, and logging audits pass.
- [ ] Privacy manifest and third-party SDK audit pass.
- [ ] Permission denial and offline/error states are tested.
- [ ] Memory-pressure, cancellation, and thermal behavior are tested.
- [ ] Privacy policy and App Store Connect privacy disclosures match actual behavior.
- [ ] App Review notes and reviewer access path are complete.

## Scope note

The current project is an early development scaffold. This checklist records requirements; it does not mean the corresponding features, audits, device tests, or App Store submission artifacts are already implemented.


## Legal onboarding gate

- First-run legal acknowledgement occurs inside the app, before app functionality proceeds; it is not an App Store installation-time prompt.
- Present the KVKK disclosure notice and Terms of Use as separate documents and record separate user actions.
- For the disclosure notice, record only that the user has read/received the information; do not ask the user to approve the notice or represent that acknowledgement as explicit consent.
- Terms acceptance must be separate from the notice acknowledgement and versioned.
- Optional, purpose-specific explicit consent (if any future processing actually requires it) must be separate, default-off, and withdrawable.
- A changed notice or terms version requires the corresponding new action.
- Public release is blocked until publisher identity, contact details, actual data flows, legal bases, retention, international transfer arrangements, and final counsel-reviewed texts are supplied.
- See `docs/PRIVACY_AND_TERMS_ANALYSIS.md` for the current legal/engineering analysis and unresolved release blockers.
