# Privacy, Personal Data, and Terms Analysis

Status: engineering/legal requirements analysis; **not a final legal opinion and not a publication-ready privacy notice or contract**.

Last reviewed: 2026-12-20.

## 1. Existing repository document review

The repository previously contained `docs/APP_STORE_READINESS.md`, an engineering checklist. It is not a privacy policy, KVKK disclosure notice, explicit-consent text, end-user licence agreement, or terms-of-use contract.

No executed provider data-processing agreements, publisher identity, legal contact details, privacy-policy URL, or final end-user contract were present in the reviewed repository files. Do not represent these documents as already existing or legally approved.

## 2. Relevant verified requirements

### Türkiye — Law No. 6698 (KVKK)

The KVKK disclosure obligation applies independently of whether a processing activity relies on explicit consent or another legal basis. At minimum, the notice must identify the data controller and any representative, processing purposes, recipients and transfer purposes, collection method and legal basis, and the data subject rights under Article 11.

The Personal Data Protection Board's Principle Decision No. 2026/347 dated 18 February 2026 says the disclosure notice and explicit-consent text must be separate. If presented on the same screen, they must have distinct headings and separate user statements. Acknowledging that the notice was read is not explicit consent; the notice itself must not be presented for approval. Where processing relies on a legal basis other than explicit consent, do not request an unnecessary consent checkbox.

Implementation consequence:
- Record “I have read and received the information” separately from acceptance of the Terms of Use.
- Do not label notice acknowledgement “I consent” or “I accept”.
- Do not bundle optional analytics, marketing, or unrelated processing consent with terms acceptance.
- If a future feature actually requires explicit consent, give it a separate, optional, purpose-specific control and allow withdrawal.
- Determine and document the legal basis for each actual processing purpose before release; do not default every purpose to consent.

Official sources:
- KVKK disclosure obligation: https://www.kvkk.gov.tr/Icerik/2033/Aydinlatma-Yukumlulugu-
- Board public announcement for Principle Decision 2026/347: https://www.kvkk.gov.tr/Icerik/8710/veri-sorumlulari-tarafindan-acik-riza-ve-aydinlatma-metinlerinin-ayri-ayri-duzenlenmesi-gerektigi-hakkinda-kisisel-verileri-koruma-kurulunun-18-02-2026-tarihli-ve-2026-347-sayili-ilke-kararina-iliskin-kamuoyu-duyurusu
- KVKK notice procedure and principles: https://www.kvkk.gov.tr/Icerik/4132/aydinlatma-yukumlulugunun-yerine-getirilmesinde-uyulacak-usul-ve-esaslar-hakkinda-teblig
- Law No. 6698: https://www.mevzuat.gov.tr/MevzuatMetin/1.5.6698.pdf

### Apple App Store

Apple requires an accessible in-app privacy policy and a privacy-policy URL in App Store Connect metadata. The policy must accurately describe data collection, use, sharing, retention, deletion, and consent withdrawal. App Store Connect privacy disclosures must match actual app and SDK behavior.

Official sources:
- App Review Guidelines, section 5.1: https://developer.apple.com/app-store/review/guidelines/
- App Store Connect app privacy: https://developer.apple.com/help/app-store-connect/manage-app-information/manage-app-privacy

A first-party legal acceptance screen belongs in the app's first-run experience. iOS does not provide an app-controlled custom contract-acceptance screen inside the App Store installation transaction. The app must gate its own functionality before proceeding on first launch.

## 3. Current and planned data-flow inventory

The following is the intended architecture, not a claim that all features are already implemented.

| Data | Intended location / recipient | Required controls |
|---|---|---|
| Provider API keys | Device Keychain, device-only | Never log; never serialize into connection metadata; delete on connection removal |
| Provider connection metadata | App container | Store only opaque Keychain reference; provide deletion |
| Chat prompts, attachments, and responses for local inference | Device-local model/runtime | No remote transmission for a local endpoint |
| Chat prompts, attachments, and responses for cloud inference | Sent to the provider explicitly selected by the user | Show provider and destination before first cloud use; explain provider's own terms/privacy policy; never claim the app controls provider retention |
| Imported model files and model metadata | Device app container; downloads from selected repository when requested | Explain source/license; delete controls; no execution of downloaded code |
| Usage/token/cost history | Intended device-local storage | No telemetry upload by default; disclose retention and deletion |
| Diagnostics | No prompt/key content; no analytics SDK currently specified | Avoid secrets, prompts, attachments, and response bodies in logs |

Before implementation of network features, create a per-provider data-flow table covering endpoint, request fields, authentication header, region/hosting where known, provider retention controls, and links to the provider's current privacy terms. Provider terms can change and are not controlled by this app.

## 3A. Verified current implementation data flows (2026-12-21)

This section records source-level behavior observed in the current `scaffold/ios-app` implementation. It is an engineering inventory, not a final legal notice or independent runtime audit.

| Data / operation | Verified current behavior | Boundary / limitation |
|---|---|---|
| Provider API keys | Raw keys are stored through the Keychain credential store. Provider connection metadata persists an opaque credential reference, not the raw key. Removing a connection deletes its credential. | Provider credentials are sent to the selected provider in the provider-specific authentication header when making model-list or inference requests. |
| Provider model discovery | The user explicitly taps model refresh. The app sends a GET request to the selected provider's model-list endpoint, with the key in the required header. Redirects are rejected; the request timeout is 30 seconds and response body is capped at 5 MiB. | The provider, hosting region, retention, and transfer mechanism must be verified against the user's actual provider account and current provider terms. |
| Chat prompts, context, attachments, and responses | The current ChatView path is cloud-only and offers OpenAI/OpenAI-compatible connections. Before each send, the UI identifies the selected connection/provider/model and endpoint origin (scheme, host, port), then asks the user to confirm transmission of the prompt, selected attachments, and submitted conversation context. The custom URL path is intentionally omitted from the visible origin to avoid exposing path-embedded routing secrets. | A local inference execution path is not currently implemented. Do not claim that prompts or attachments are processed locally. The app cannot control provider-side retention or onward processing. |
| Conversation history and attachment bytes | Conversation records and attachment BLOBs are stored in the app's SQLite conversation store under an iOS directory configured with `completeUntilFirstUserAuthentication` file protection. The user-triggered archive is a JSON document containing conversations and attachments; import is user-triggered and conversation deletion is confirmation-gated. No automatic app-level conversation expiry is implemented; deletion is user-initiated. | This source-level finding does not establish OS backup treatment, exported-file destination protection, or provider-side deletion. A publisher-approved retention policy and actual platform backup behavior remain to be confirmed before publication. |
| Generic web search | Web search is disabled by default. The user supplies and enables an endpoint. Queries are sent using GET; remote endpoints require HTTPS, redirects are rejected, timeout is 15 seconds, and response bodies are capped at 1 MiB. The adapter does not add provider credentials. | The endpoint operator receives the search query and controls its own logs, retention, hosting region, and onward disclosure. No built-in search provider is selected by the app. |
| Retrieved search content | Search results are bounded and wrapped as untrusted data before being inserted into model context. | This is a prompt-boundary mitigation, not a guarantee that prompt injection is impossible. |
| Diagnostics and telemetry | A source inspection of the 40 current `App/**/*.swift` files found no direct `print`, `debugPrint`, `NSLog`, `Logger`, or `os_log` calls. UI error surfaces for provider, chat, and attachment flows use typed safe messages or static fallbacks. | This is source inspection, not device log capture or an independent audit of OS logs, third-party services, or future dependencies. No analytics/advertising SDK is currently specified in the app source. |
| Required-reason API declaration | The bundled `PrivacyInfo.xcprivacy` declares UserDefaults access with reason `CA92.1`; CI validates the manifest in the built app bundle. | Manifest correctness does not replace a full data inventory, privacy policy, or App Store privacy disclosure. |

The following items remain unverified and must not be guessed in a public notice: publisher/controller identity and contact details; actual provider account regions and transfer mechanisms; provider-side retention/deletion controls; OS backup treatment; final retention periods; legal bases for each processing purpose; and any support, crash-reporting, analytics, or backend service introduced outside the inspected source.

## 4. Required legal documents before public release

### A. KVKK disclosure notice (Aydınlatma Metni)

Must be tailored to the actual publisher and actual data flows. It must include:
1. Data controller's full legal identity and, where applicable, representative details.
2. Each category of personal data processed and the source/collection method.
3. Specific purposes and the applicable KVKK Article 5/6 legal basis for each purpose.
4. Recipients, recipient categories, transfer purposes, and international-transfer mechanism where applicable.
5. Retention periods or objective criteria for determining them.
6. Article 11 data-subject rights and a valid application channel/method.
7. Contact details and any applicable VERBIS information, as determined by counsel.

### B. Terms of Use

Must be a separate contract, reviewed for the actual business model. At minimum address:
- Publisher identity, scope, eligibility, and contract formation.
- Local inference versus user-directed third-party cloud inference.
- User responsibility for provider accounts, API keys, model licences, and lawful inputs.
- Third-party provider terms, service availability, pricing, rate limits, and provider-side data handling.
- Acceptable-use and prohibited-use rules.
- Intellectual-property ownership and licence boundaries for app, model files, and user content.
- Warranty disclaimers and liability limits to the extent legally enforceable.
- Updates, suspension/termination, complaint and support channels.
- Governing law, dispute resolution, consumer rights, and mandatory statutory rights.
- Effective date and version history.

### C. Provider-specific cloud disclosure

Before a cloud request, identify the provider and explain that prompt/context/attachments and response data are transmitted to that provider. Link to that provider's current privacy information and terms. Do not imply that accepting this app's terms also accepts or overrides a provider's contract.

### D. Explicit consent (only where actually required)

Do not use a blanket “all personal data” consent. If a particular optional purpose has no other applicable legal basis, create a separate purpose-specific consent statement, separate accept/decline actions, and a withdrawal path. The app currently has no analytics/advertising SDK requirement; keep telemetry disabled by default.

## 5. Onboarding behavior

The code model `LegalAcknowledgement` records two independent actions:
- Notice acknowledgement: document version and timestamp.
- Terms acceptance: document version and timestamp.

A change to either document version requires the corresponding new action. Notice acknowledgement alone does not complete onboarding. This data model intentionally does not treat notice acknowledgement as consent.

The visible onboarding screen must:
- Show the full notice and terms, not hide them behind an unexplained checkbox.
- Use separate actions and clear labels.
- Keep optional consents separate and default-off.
- Provide links to the full current documents from Settings after onboarding.
- Avoid collecting unnecessary identity data just to record acceptance.
- Record the document version and timestamp locally; never send the record to analytics.
- Explain how a user can withdraw optional consent and delete local data.

## 6. Release blockers / information still required

Do not publish or label the legal documents final until all are resolved:
- Publisher's legal name and legal form.
- Country of establishment, registered address, and official privacy/contact email.
- Whether the publisher operates as data controller, and any processor/representative arrangements.
- Actual backend, crash reporting, analytics, telemetry, CDN, model repository, and support services (if any).
- Final provider integrations and data transfer destinations/regions.
- Per-purpose legal basis, retention periods, and international transfer analysis.
- Final privacy policy URL and support URL.
- Consumer-law review of Terms of Use and KVKK review by qualified Turkish counsel.
- If targeting EEA/UK users, separate GDPR/UK GDPR applicability, lawful-basis, rights, representative, and transfer review.

Do not insert invented company details, generic legal bases, fabricated retention periods, or blanket provider assurances. Re-run the data inventory whenever an SDK, endpoint, provider, or telemetry feature is added.

## 7. Engineering status

The legal acknowledgement model and unit tests are an implementation foundation only. A production onboarding UI, final legal text, publisher identity, public policy hosting, App Store Connect disclosures, and legal review remain incomplete. Automated CI success cannot certify legal compliance.


## 8. Developer / publisher risk-allocation documents

The product requirement is broader than a privacy policy. Before public release, prepare a counsel-reviewed legal document set that explains the app's scope, allocates user responsibilities fairly, and limits exposure only to the extent permitted by mandatory law.

Required documents:
1. **End User Licence Agreement (EULA):** licence grant, restrictions, intellectual property, reverse engineering restrictions to the extent enforceable, and termination.
2. **Terms of Use:** user eligibility, permitted/prohibited use, user inputs, API key/provider account responsibility, fees if any, acceptable-use rules, suspension, support, governing law and consumer rights.
3. **AI Output and Risk Disclosure:** outputs may be inaccurate, incomplete, biased, or unsuitable; users must independently verify outputs and must not rely on them as professional advice or as the sole basis for safety-critical, medical, legal, financial, or other high-impact decisions.
4. **Third-Party Services Disclosure:** identify that cloud prompts/context/files may be transmitted to the provider selected by the user; provider terms, availability, pricing, retention, and processing are controlled by that provider and may change. Do not promise that this app can override provider policies.
5. **Warranty and Liability Terms:** describe the app's actual support/availability commitments, exclusions and caps only where lawful, and preserve mandatory consumer rights and liability that cannot legally be excluded.
6. **KVKK Privacy Notice:** separate from the contract and from any explicit consent.
7. **Purpose-specific consent forms:** only for processing that actually requires consent; separate, optional, and withdrawable.

Legal boundary:
- Do not use a blanket clause purporting to exclude all developer/publisher liability.
- Turkish Code of Obligations No. 6098 Article 115 makes advance exclusion of liability for gross fault absolutely void.
- Turkish Consumer Protection Law No. 6502 Article 5 makes unfair consumer contract terms absolutely void.
- A user's acceptance does not remove statutory data-controller/security duties under KVKK Articles 10 and 12.
- A contract cannot guarantee that no claim will ever be filed. The goal is clear disclosure, fair enforceable terms, demonstrable user acknowledgement, sound engineering, and a defensible record of compliance.

Publisher/developer identity:
- The consumer-facing contract must identify the actual contracting publisher/data controller. A software developer employed or contracted to build the app is not automatically the same legal person as the publisher.
- If development is performed for a separate publisher, a separate business-to-business development agreement should address IP ownership/licence, confidentiality, security obligations, acceptance criteria, maintenance, incident cooperation, indemnities, and allocation of third-party claims.
- Do not invent publisher identity, address, support contact, or legal status. These are release blockers until supplied and reviewed.

Onboarding evidence:
- Present the EULA and Terms as separate documents with explicit acceptance controls.
- Present the KVKK notice separately as an acknowledgement of receipt/read, not as consent.
- Present AI risk and third-party cloud disclosures before the relevant feature is first used; require a clear affirmative acknowledgement where appropriate.
- Save document version, timestamp, and acceptance/acknowledgement event locally; provide the user access to the accepted version. Do not collect extra identity data solely for this record.
- When a material contract version changes, require renewed acceptance before continued use where legally appropriate; keep prior versions for defensible audit history without retaining unnecessary personal data.
- Make optional consent independent, default-off, and revocable.

This is a product/legal requirements specification, not final legal drafting. Turkish counsel must adapt the actual documents to the publisher, monetization model, real data flows, consumer-facing distribution, and any cross-border processing before release.
