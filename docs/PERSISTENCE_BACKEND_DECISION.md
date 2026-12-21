# Persistence backend decision

- Date: 2026-12-21
- Status: Accepted for V1 implementation
- Scope: conversation metadata and message persistence only

## Decision

Use the operating system's SQLite library (\`libsqlite3\` / \`SQLite3\`) behind the existing \`ConversationRepository\` boundary. Do not add a third-party database package. Keep the existing JSON archive codec as the import/export interchange format and as the one-time legacy migration source.

This selects the production backend; it does not mean the production SQLite repository or migration is complete. Those remain P2 implementation and acceptance work.

## Evidence

The comparison used the same bounded workload on both backends: 100 conversations, 300 messages, identical fixture content, the same migration/export/import/recovery/deletion contract, and metadata-only summary reads. Each CI run is a single bounded probe, not a stress test or production benchmark.

| Platform / run | Backend | Save 100 conversations | List summaries | Read 10 conversations | Store directory |
|---|---|---:|---:|---:|---:|
| macOS 26 / Xcode 26.6, \`c727878f\` | SwiftData | 362.9 ms | 2.315 ms | 3.563 ms | 2,878,904 B |
| macOS 26 / Xcode 26.6, \`c727878f\` | SQLite | 48.0 ms | 0.165 ms | 0.288 ms | 3,332,896 B |
| Ubuntu 26.04 / isim, \`f00b992f\` | SwiftData | 1,037.2 ms | 1.17 ms | 16.72 ms | 3,180,456 B |
| Ubuntu 26.04 / isim, \`f00b992f\` | SQLite | 53.9 ms | 0.779 ms | 0.747 ms | 3,320,536 B |

Across these probes, SQLite was faster for all measured operations. On macOS it was approximately 7.6× faster for saves, 14.1× faster for summary listing, and 12.4× faster for ten lookups. On isim it was approximately 19.2×, 1.5×, and 22.4× faster respectively. SQLite used more store bytes: about 15.8% more in the macOS run and 4.4% more in the isim run (approximately 0.14–0.45 MB in these bounded stores).

The legacy archive compatibility test passed on isim in \`f00b992f\` (179 tests, zero failures). The corresponding macOS run was cancelled before XCTest completed when the deletion-safety follow-up superseded it; the current \`799c92b9\` macOS run must revalidate the full suite. The metrics above are directional evidence only and must not be presented as production performance guarantees.

## Rationale

- SQLite materially outperformed SwiftData on write and point-read workloads on both measured environments.
- Metadata-only summary listing also favored SQLite on both environments.
- The absolute storage difference is small for the tested dataset and does not outweigh the measured latency advantage.
- SQLite provides explicit transactions, foreign-key enforcement, WAL journaling, \`synchronous=FULL\`, \`PRAGMA integrity_check\`, and the online backup API.
- The platform SQLite library avoids a new package dependency and keeps the project open-source at the dependency layer.

## Required implementation constraints

1. Preserve the current JSON archive schema (\`schemaVersion\`, existing Foundation date coding, sorted keys and conversation IDs). Do not invent a parallel archive format.
2. Import a legacy archive transactionally. Validate it before mutation, verify the imported records and message order, and preserve the source until verification succeeds.
3. After verified migration, remove stale legacy primary/backup copies so an explicit later deletion cannot be undone by restoring an old archive.
4. Use WAL, \`synchronous=FULL\`, foreign keys, bounded busy timeout, and explicit schema version migrations.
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
