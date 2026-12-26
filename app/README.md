# Local AI Notes — Flutter app

Offline-first, privacy-first notes for Android and iOS.

**Status:** Phase 0 (foundation), Phase 1 (Local Notes MVP), and Phase 2
(Local Assistant) are complete. Phase 3 (voice) has not started. See
[`../build.md`](../build.md) for the phase summaries,
[`../local-ai-notes-roadmap.md`](../local-ai-notes-roadmap.md) for the
roadmap, and [`../docs/phase2-decisions.md`](../docs/phase2-decisions.md)
for engine/tier/license decisions and the clean-room policy.

## What works now

- Local notes in SQLite (Drift) with UUIDs, autosave, tags,
  pin/archive/trash/restore, undo delete, delete forever, and empty trash.
- Full-text search (SQLite FTS5) plus view and tag filters.
- JSON backup export (copy to clipboard) and import (paste, optional replace)
  from Settings, plus confirmed "Delete all local data".
- Outbox events recorded in the same transaction as every note mutation
  (local-only; no sync worker exists yet).
- **Local Assistant** (fully offline, deterministic — no model or network):
  - Ask common questions from the bundled 19-entry FAQ (keyword/token
    matching) or say `help`.
  - Commands: create note, rename/append/delete note, search notes,
    summarize a note (extractive only), open a note or screen
    (notes, pinned, archived, trash, settings, assistant), and dial a
    number or the configured help line.
  - Every mutating or external action (`create_note`, `update_note`,
    `append_to_note`, `delete_note`, `dial_phone`) is shown as a proposal
    card and runs only after you confirm it. One proposal is pending at a
    time; a new message cancels it. Deletes move the note to Trash and offer
    immediate Undo.
  - "Delete everything / all notes / erase all data" never proposes a note
    action — it points to the confirmed Delete all data flow in Settings.
- All optional AI/cloud/sync/voice features are still off by default
  (`FEATURE_LOCAL_MODEL`, `FEATURE_VOICE`, `FEATURE_CLOUD_AI`, `FEATURE_SYNC`
  default `false`). No model files are bundled or downloaded.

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

Optional assistant help line (used only by the confirmed `call help`
action; empty by default):

```powershell
flutter run --dart-define=HELP_PHONE_NUMBER="+91 98765 43210"
```

## Tests

```powershell
flutter test
```

Suites cover schema v1 + FTS triggers, FTS query building, repository
CRUD/search/trash/outbox/backup/persistence, widget flows (search, filters,
autosave, card actions, settings backup/import/delete, shell navigation), and
the Phase 2 assistant: strict action schema, rule parser, FAQ catalog +
matcher, extractive summarizer, local assistant service, controller
(confirm/cancel/undo/supersede/failure/log safety), and widget flows (FAQ,
create, append/rename, delete + Undo, search/open note, summarize, screens,
dial with confirm/cancel). 114 tests total.

## Contributor notes

- Material widgets come from `package:material_ui/material_ui.dart` on this
  Flutter version (not `package:flutter/material.dart`).
- Drift codegen: `dart run build_runner build` (plain command; build_runner
  2.17 ignores `--delete-conflicting-outputs`). Do not add
  `sqlite3_flutter_libs`; Drift uses `sqlite3` native assets.
- AI/cloud/voice features are behind `FeatureFlags` and must stay optional.
  Phase 2 added no model/runtime dependency; only `url_launcher`
  (BSD-3-Clause) for the confirmed dialer action — see
  [`../THIRD_PARTY_NOTICES.md`](../THIRD_PARTY_NOTICES.md).
- Clean-room rule: features/ideas from any notes app are fine, but do not
  copy code/assets from closed-source apps or AGPL/GPL projects (Joplin,
  Standard Notes, Logseq are AGPL and off-limits for code). Keep runtime and
  model dependencies permissively licensed and attributed.
- Never log note text, titles, tags, transcripts, phone numbers, queries, or
  other personal data; use `AppLogger` with whitelisted keys (`mode`,
  `status`, `count`, etc.).
- `android/gradle.properties` sets `kotlin.incremental=false` so debug APK
  builds do not fail on locked Kotlin incremental cache files on Windows.
- iOS builds require macOS/Xcode and are still unverified.
