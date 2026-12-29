# Persistence backend decision

- Date: 2026-12-21
- Status: Accepted and implemented as the V1 conversation persistence backend; Stage 4 acceptance remains evidence-gated
- Scope: conversation metadata and message persistence only

## Decision

Use the operating system's SQLite library (`libsqlite3` / `SQLite3`) behind the existing `ConversationRepository` boundary. Do not add a third-party database package. Keep the existing JSON archive codec as the import/export interchange format and as the one-time legacy migration source.

This decision selects SQLite as the production V1 backend. The repository, schema migrations, transactional persistence, WAL configuration, integrity checks, recovery behavior, and archive import/export are present in the current implementation. This does not by itself close every Stage 4 acceptance criterion; the roadmap remains authoritative for remaining test and device evidence.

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

## Implementation status and remaining acceptance

Implemented in the current codebase:
- Production SQLite repository is wired through the application composition root and `ConversationRepository` boundary.
- WAL, `synchronous=FULL`, foreign keys, bounded busy timeout, transactions, schema migrations, integrity checks, and explicit recovery/restore behavior are implemented.
- Versioned JSON archive import/export is bounded and validated before mutation; the legacy archive import path is transactional and preserves the source until verification succeeds.
- Focused repository, migration, recovery, deletion, interrupted-write, and archive compatibility tests exist in the current test suite.

Remaining acceptance is evidence review, not backend selection or adapter implementation:
- Confirm the complete Stage 4 migration, interrupted-write, recovery, explicit deletion/backup invalidation, and archive-transfer acceptance against current tests and exact-commit CI.
- Verify database and WAL/SHM file-protection behavior on supported physical iOS devices; simulator/Linux checks are not physical-device evidence.
- Keep broad final stress/soak validation in its scheduled final-validation phase.

Do not reopen the SwiftData-versus-SQLite decision without new comparative evidence and explicit approval. Attachment byte storage/deletion ownership remains outside this decision and is governed by its own lifecycle scope.
