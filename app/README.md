# Local AI Notes — Flutter app

Offline-first, privacy-first notes for Android and iOS.

**Status:** Phase 0 (foundation) and Phase 1 (Local Notes MVP) are complete.
Phase 2 (local assistant) has not started. See [`../build.md`](../build.md) for
the phase summaries and [`../local-ai-notes-roadmap.md`](../local-ai-notes-roadmap.md)
for the roadmap.

## What works now

- Local notes in SQLite (Drift) with UUIDs, autosave, tags,
  pin/archive/trash/restore, undo delete, delete forever, and empty trash.
- Full-text search (SQLite FTS5) plus view and tag filters.
- JSON backup export (copy to clipboard) and import (paste, optional replace)
  from Settings, plus confirmed "Delete all local data".
- Outbox events recorded in the same transaction as every note mutation
  (local-only; no sync worker exists yet).
- All optional AI/cloud/sync/voice features are off by default; the assistant
  tab is still a placeholder.

## Quick start

```powershell
flutter pub get
flutter analyze
flutter test
flutter run
```

Build-time flags (all AI/cloud/sync features default off):

```powershell
flutter run --dart-define=APP_ENV=dev --dart-define=FEATURE_VOICE=false
```

## Tests

```powershell
flutter test
```

Suites cover schema v1 + FTS triggers, FTS query building, repository
CRUD/search/trash/outbox/backup/persistence, and widget flows (search, filters,
autosave, card actions, settings backup/import/delete, shell navigation).

## Contributor notes

- Material widgets come from `package:material_ui/material_ui.dart` on this
  Flutter version (not `package:flutter/material.dart`).
- Drift codegen: `dart run build_runner build` (plain command; build_runner
  2.17 ignores `--delete-conflicting-outputs`). Do not add
  `sqlite3_flutter_libs`; Drift uses `sqlite3` native assets.
- AI/cloud/voice features are behind `FeatureFlags` and must stay optional.
- Never log note text, titles, tags, transcripts, or other personal data; use
  `AppLogger` with whitelisted keys (`count`, `mode`, `status`, etc.).
