# Persistence backend decision

- Date: 2026-12-21
- Status: Accepted for V1 implementation
- Scope: conversation metadata and message persistence only

## Decision

Use the operating system's SQLite library (`libsqlite3` / `SQLite3`) behind the existing `ConversationRepository` boundary. Do not add a third-party database package. Keep the existing JSON archive codec as the import/export interchange format and as the one-time legacy migration source.

This selects the production backend; it does not mean the production SQLite repository or migration is complete. Those remain P2 implementation and acceptance work.

## Evidence

The comparison used the same bounded workload on both backends: 100 conversations, 300 messages, identical fixture content, the same migration/export/import/recovery/deletion contract, and metadata-only summary reads. The benchmark now performs three independent samples per backend and reports the median. These are bounded prototype measurements, not stress tests or production guarantees.

| Platform / run | Backend | Save 100 conversations | List summaries | Read 10 conversations | Store directory |
|---|---|---:|---:|---:|---:|
| macOS 26 / Xcode 26.6, `bb0d9b02` | SwiftData | 306.88 ms | 2.382 ms | 4.018 ms | 2,961,328 B |
| macOS 26 / Xcode 26.6, `bb0d9b02` | SQLite | 53.97 ms | 0.150 ms | 0.359 ms | 3,308,176 B |
| Ubuntu 26.04 / isim, `bb0d9b02` | SwiftData | 586.56 ms | 0.711 ms | 10.237 ms | 3,176,336 B |
| Ubuntu 26.04 / isim, `bb0d9b02` | SQLite | 32.77 ms | 0.445 ms | 0.317 ms | 3,328,776 B |

SQLite was faster for all measured operations on both environments. On macOS it was approximately 5.7× faster for saves, 15.9× faster for summary listing, and 11.2× faster for ten lookups. On isim it was approximately 17.9×, 1.6×, and 32.3× faster respectively. SQLite used more store bytes: about 11.7% more in the macOS run and 4.8% more in the isim run (approximately 0.15–0.35 MB in these bounded stores).

Both backends produced the same 53,397-byte archive. The legacy archive compatibility test and deterministic migration-order tests passed in the exact `bb0d9b02` CI runs: isim `50727689577` and macOS/iOS `50727689597`, 179 tests each with zero failures. The iOS Simulator install/launch step passed. The preceding `f00b992f` macOS run was cancelled while XCTest was in progress and is not used as evidence.

## Rationale

- SQLite materially outperformed SwiftData on write, summary, and point-read workloads on both measured environments.
- The absolute storage difference is small for the tested dataset and does not outweigh the measured latency advantage.
- SQLite provides explicit transactions, foreign-key enforcement, WAL journaling, `synchronous=FULL`, `PRAGMA integrity_check`, and the online backup API.
- The platform SQLite library avoids a new package dependency and keeps the project open-source at the dependency layer.

## Required implementation constraints

1. Preserve the current JSON archive schema (`schemaVersion`, existing Foundation date coding, sorted keys and conversation IDs). Do not invent a parallel archive format.
2. Import a legacy archive transactionally. Validate it before mutation, verify the imported records and message order, and preserve the source until verification succeeds.
3. After verified migration, remove stale legacy primary/backup copies so an explicit later deletion cannot be undone by restoring an old archive.
4. Use WAL, `synchronous=FULL`, foreign keys, bounded busy timeout, and explicit schema version migrations.
5. Keep all persisted message history. Do not add silent context trimming, expiry, or automatic conversation deletion.
6. Explicit conversation deletion must remove the primary records and invalidate local recovery backups. User-exported archives remain user-controlled copies.
7. Attachment byte storage and deletion ownership are not part of this decision; P4 must define their lifecycle separately.
8. Keep database operations behind the repository boundary; UI and Domain code must not issue raw SQL.

## Consequences and remaining work

- Implement the production SQLite adapter and wire it through the composition root.
- Add first-launch migration from the existing file archive with rollback-safe failure handling.
- Port the shared contract tests to the production adapter and add reopen/restart, migration, backup invalidation, and archive round-trip coverage.
- Verify iOS file protection for the database and its WAL/SHM sidecars.
- Keep simulator/device validation and broad final stress/soak tests in their scheduled roadmap phases.
