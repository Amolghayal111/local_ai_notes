# Local AI Notes — Build Log

**Phase 0:** COMPLETE. **Phase 1:** COMPLETE. **Phase 2:** NOT started.

- **Project root:** `F:\Opencode_Project1\AI_Notes1`
- **Flutter app:** `F:\Opencode_Project1\AI_Notes1\app` (Android + iOS only)
- **Roadmap copies:** `AI_Notes1\local-ai-notes-roadmap.md` and `F:\Opencode_Project1\local-ai-notes-roadmap.md` (Phase 0 and Phase 1 checked; original in `C:\Users\Lenovo\.opencode\plan\` untouched)
- **Git repository:** `F:\Opencode_Project1\AI_Notes1` (branch `main`, remote `origin` = `https://github.com/Amolghayal111/local_ai_notes.git` — **private** repo under `Amolghayal111`). This file is the checkpoint.
- **Commit policy:** after every successful build + test cycle (`dart format`, `flutter analyze`, `flutter test`, and APK build/smoke when applicable), update this `build.md` and commit + push to `origin/main`.
- **Locked defaults:** offline-first, local-only MVP, no login, English-first, push-to-talk voice later, on-demand models; `FEATURE_CLOUD_AI`, `FEATURE_SYNC`, `FEATURE_VOICE`, `FEATURE_LOCAL_MODEL` all default `false`.

---

## Phase 0 — Foundation (Complete)

**Goal:** runnable Flutter skeleton for Android/iOS with tooling, dependencies, routing, state, feature flags, privacy-safe logging/error handling, and app shell. No persistence or AI logic in Phase 0.

### Delivered
- Flutter 3.50.3 / Dart 3.14.3 project at `app/`, display name **Local AI Notes**, package `local_ai_notes`, Android applicationId `com.localainotes.local_ai_notes`; Android `minSdk 26`, iOS deployment target `15.0`.
- Material widgets imported from `package:material_ui/material_ui.dart` (Flutter 3.50 no longer uses `package:flutter/material.dart`).
- Dependencies (resolved): `flutter_riverpod 3.5.0`, `go_router 18.2.1`, `drift 2.36.0`, `path_provider 2.1.7`, `path 1.9.1`, `flutter_secure_storage 11.2.0`, `uuid 4.7.0`, `material_ui 1.14.0`, `cupertino_icons 1.0.9`; dev: `drift_dev 2.36.0`, `build_runner 2.17.2`, `flutter_lints 6.0.0`.
- No `sqlite3_flutter_libs` (0.6.0 is EOL); Drift uses `sqlite3 3.9.4` native assets.
- Feature-first structure: `lib/core/`, `lib/features/`, `test/`.
- App shell: Notes home (brand, offline/private pills, empty state, FAB), editor preview, assistant placeholder, settings placeholder, bottom nav (Notes / Assistant / Settings).
- Build-time config: `APP_ENV` (`dev|staging|prod`, falls back to `dev`); `FeatureFlags` from `--dart-define=FEATURE_*`; `AppConfig.preview` safe defaults.
- Settings (Phase 0): AI mode + voice controls in memory via Riverpod `SettingsController`; data/export/import/delete tiles shown disabled with "Soon"; voice switch enabled only when `FEATURE_VOICE=true`; Cloud AI tile copy reflects `FEATURE_CLOUD_AI`.
- `AppLogger`: event names must match `[a-z0-9_.-]{1,64}` else `invalid_event`; metadata keys limited to `environment, route, screen, feature, mode, status, phase, count, duration_ms`; unknown keys and values not matching `[A-Za-z0-9_./:-]{1,80}` become `[redacted]`; error logs include only sanitized exception type, never messages.
- `AppErrorHandler`: sets `FlutterError.onError`, `PlatformDispatcher.onError`, and `ErrorWidget.builder` (friendly `AppErrorFallback`); installed from `main()`.
- Material 3 light/dark theme seeded from `#0F766E`; `StatusPill`; `GoRouter` in a provider with `StatefulShellRoute.indexedStack` for `/notes`, `/assistant`, `/settings` and root-level `/note/new` that hides the bottom nav.
- Verification: `flutter analyze` clean, `flutter test` 12 passing, `flutter build apk --debug` succeeded, APK installed and cold-launched on `Medium_Phone` emulator.
- Machine setup outside repo: NDK `28.2.13676358` installed into `F:\Android_All\sdk`; Gradle also pulled SDK Platform 35 and CMake 3.22.1.
- Not built in Phase 0: Drift schema/DB, persistence, search, assistant logic, voice, models, cloud, sync, release signing, custom launcher icon/splash.
- Phase 0 artifact: `AI_Notes1/artifacts/phase0_home.png`.

### Phase 0 file map (under `app/`)
| File | Purpose |
|---|---|
| `lib/main.dart` | Binding, config/logger creation, error handler install, `ProviderScope` overrides, `app.start` log. |
| `lib/app.dart` | `MaterialApp.router` with `appRouterProvider`, themes, app name. |
| `lib/core/config/app_config.dart` | `AppConfig`, `AppEnvironment`, build-time env parsing. |
| `lib/core/config/feature_flags.dart` | `FeatureFlags` (cloudAi/sync/voice/localModel), env factory. |
| `lib/core/providers/app_providers.dart` | `appConfigProvider`, `appLoggerProvider`. |
| `lib/core/logging/app_logger.dart` | Privacy-safe logger (`debug/info/warning/error`), sanitization rules. |
| `lib/core/errors/app_error_handler.dart` | Global Flutter/platform error hooks + fallback widget. |
| `lib/core/theme/app_theme.dart` | Light/dark Material 3 themes. |
| `lib/core/router/app_routes.dart` | Route constants. |
| `lib/core/router/app_router.dart` | `appRouterProvider`; shell branches + root editor route. |
| `lib/core/widgets/status_pill.dart` | Rounded status badge. |
| `lib/features/shell/presentation/app_shell.dart` | Shell `Scaffold` + `NavigationBar`. |
| `lib/features/notes/presentation/notes_list_page.dart` | Phase 0 empty-state home (rebuilt in Phase 1). |
| `lib/features/notes/presentation/note_editor_page.dart` | Phase 0 preview editor (rebuilt in Phase 1). |
| `lib/features/assistant/presentation/assistant_page.dart` | Static "On-device assistant" placeholder. |
| `lib/features/settings/domain/settings_state.dart` | `AiMode`, `SettingsState`. |
| `lib/features/settings/application/settings_controller.dart` | In-memory `SettingsController` + provider. |
| `lib/features/settings/presentation/settings_page.dart` | Gated settings shell (updated in Phase 1). |
| `test/` (4 files) | App shell widgets, app config, logger privacy, settings controller. |
| Platform files edited | `android/app/build.gradle.kts` (`minSdk = 26`), `AndroidManifest.xml` (label), `ios/Runner/Info.plist` (`CFBundleDisplayName`). |

---

## Phase 1 — Local Notes MVP (Complete)

**Goal:** full offline notes CRUD with pin/archive/trash/restore, tags, FTS5 search, autosave, JSON backup export/import, Drift schema v1 (notes/tags/note_tags/outbox_events/settings), and migration test.

### Delivered
- **Schema v1** (`lib/data/db/app_database.dart`): `notes` (UUID text PK, title, body, created/updated/deleted ms, isPinned, isArchived, source, version), `tags` (UUID text PK, unique name, createdAt), `note_tags` (composite PK, FK cascade to both), `outbox_events` (UUID PK, entityType, entityId, operation, payloadJson, baseVersion, status default `pending`, retryCount, lastError, createdAt), `settings` (key PK, valueJson, updatedAt).
- **FTS5:** external-content virtual table `notes_fts` (`content='notes'`, `unicode61`) with AI/AD/AU sync triggers; indexes on updated_at, deleted_at, pinned, archived, note_tags and outbox(status, created_at); `PRAGMA foreign_keys=ON`; `user_version=1`.
- **Codegen:** `lib/data/db/app_database.g.dart` generated with `dart run build_runner build` (build_runner 2.17 ignores `--delete-conflicting-outputs`).
- **DB open:** `AppDatabase.open()` → `NativeDatabase.createInBackground(File(getApplicationSupportDirectory()/local_ai_notes.sqlite))`; `AppDatabase.inMemory()` for tests.
- **Domain** (`lib/domain/`): `Note`/`NoteSource`/`NotesView`/`Tag`/`NoteWithTags`, backup models (`BackupPayload` format `local_ai_notes.backup`, version 1, `BackupNote`, `ImportResult`, `BackupFormatException`), `NotesRepository` contract + `NoteNotFoundException`.
- **Repository** (`DriftNotesRepository`): watch notes by view/query/tag; create/update/soft delete/restore/permanent delete/empty trash/delete all local data; tag normalization (trim, lowercase, strip leading `#`, collapse whitespace, 40-char cap, de-dupe); every mutation writes its note/tag changes plus one outbox event in a single transaction; `getTagsForNote` for the editor.
- **Search:** `buildFtsQuery` tokenizes letters/digits, lowercases, quotes each token as `"token"*` and joins with `AND`, so FTS operators/punctuation typed by users cannot break queries; empty/whitespace queries skip FTS; punctuation-only queries return no hits.
- **Backup:** export produces indented JSON with all notes (including trashed/archived/pinned) and tags; import validates JSON/format/version/notes, skips existing IDs by default or overwrites when `replaceExisting: true` (bumps local version), preserves trash/pin/archive state and tags, and writes outbox events.
- **Providers** (`lib/data/providers/notes_providers.dart`): `appDatabaseProvider` (closes DB on scope dispose), `notesRepositoryProvider`, `notesFilterProvider` (`NotesFilterController`: view, query, tag), `notesListProvider` (reactive stream), `tagsProvider`, `noteProvider`.
- **Notes list UI:** search field (250 ms debounce, clear), view chips Notes/Pinned/Archived/Trash, tag filter chips, note cards (title, snippet, tag chips, pinned icon, archived marker, timestamp, overflow menu), context actions pin/unpin, archive/unarchive, move to trash (SnackBar Undo), restore, delete forever (confirm), Empty trash (confirm), empty/loading/error states with retry, FAB hidden in Trash.
- **List semantics:** Notes shows all non-archived, non-trashed notes (pinned first); Pinned shows pinned only; Archived shows archived; Trash shows soft-deleted; search + tag filter combine with any view.
- **Editor UI:** editable title/body, comma-separated tags, autosave 600 ms debounce, immediate Save button, status line (`Draft not saved yet`, `Unsaved changes`, `Saving…`, `Saved`, `Not saved`), flush on back via `PopScope`, new note created on first save, existing note loaded via `/note/:noteId`, failed loads show a message + Go back.
- **Settings UI:** Export notes (selectable JSON + Copy to clipboard), Import backup (paste JSON, optional replace switch, format errors shown), Delete all local data (confirmation) are now live; AI/voice/cloud controls remain flag-gated or disabled; version string `1.0.0 • Local-first`.
- **Logging additions** (no note text/titles/tags/IDs): `note.created`, `note.updated`, `note.trashed`, `note.restored`, `note.purged`, `trash.emptied`, `trash.empty_failed`, `note.action_failed`, `note.load_failed`, `note.save_failed`, `backup.exported`, `backup.imported`, `backup.export_failed`, `backup.import_failed`, `local_data.cleared`, `local_data.clear_failed`; metadata limited to `count`, `mode`, `status`.
- `FeatureFlags` now implements `==`/`hashCode`; `app/README.md` rewritten; both roadmap copies have Phase 1 checked.

### Phase 1 files added/changed (under `app/`)
| File | Change |
|---|---|
| `lib/data/db/app_database.dart` (+ `.g.dart`) | Drift schema v1, FTS triggers/indexes, file/in-memory openers. |
| `lib/data/search/fts_query.dart` | Safe FTS5 MATCH query builder. |
| `lib/data/repositories/drift_notes_repository.dart` | Repository implementation, outbox, backup, tag normalization. |
| `lib/data/providers/notes_providers.dart` | DB/repository/filter/list/tags/note providers. |
| `lib/domain/entities/note.dart` | Note, Tag, views, sources, `NoteWithTags`. |
| `lib/domain/entities/backup.dart` | Backup payload models + import result/format error. |
| `lib/domain/repositories/notes_repository.dart` | Repository interface. |
| `lib/features/notes/presentation/notes_list_page.dart` | Rebuilt as searchable, filterable live list with actions. |
| `lib/features/notes/presentation/note_list_tile.dart` | New note card, action enum/menu, timestamp formatter. |
| `lib/features/notes/presentation/note_editor_page.dart` | Rebuilt with load/autosave/tags/status. |
| `lib/features/settings/presentation/settings_page.dart` | Export/import/delete dialogs wired; version copy updated. |
| `lib/core/router/app_routes.dart`, `app_router.dart` | Added `/note/:noteId` edit route. |
| `lib/core/config/feature_flags.dart` | Value equality + doc wording. |
| `test/helpers/test_app.dart` | In-memory DB harness + overrides for widget tests. |
| `test/data/db/app_database_test.dart` | Schema v1, user_version, FK, objects, FTS trigger sync test. |
| `test/data/search/fts_query_test.dart` | Query builder unit tests. |
| `test/data/repositories/drift_notes_repository_test.dart` | CRUD, pin/archive, search/tags, trash, outbox, backup, file persistence. |
| `test/features/notes/notes_flow_test.dart` | Widget flows: search/filter, card actions, undo, autosave. |
| `test/features/settings/settings_backup_flow_test.dart` | Widget flow: export, invalid import, skipped import, delete all. |
| `test/app_shell_test.dart`, `test/core/config/app_config_test.dart` | Updated for DB overrides and Phase 1 UI. |
| `README.md` | Updated status/usage. |

### Verification
| Check | Command | Result |
|---|---|---|
| Format | `dart format lib test` | Clean |
| Analyze | `flutter analyze` | **No issues found** |
| Tests | `flutter test` | **49 tests passed** (schema/FTS, repo, widget flows, Phase 0 suites) |
| Android build | `flutter build apk --debug` | Success → `app/build/app/outputs/flutter-apk/app-debug.apk` |
| On-device smoke | `Medium_Phone` emulator: uninstall, fresh install, launch | Cold launch OK; DB created (`files/local_ai_notes.sqlite`, 94 KB) |
| Autosave on device | Typed title "Doctor visit", body "Bring insurance card", tags "health,checkup" via adb → status `Saved` | Card appears in Notes with tags `#checkup`, `#health` |
| Persistence on device | `am force-stop` → relaunch | Note still visible in Notes (screenshot `phase1_persisted.png`) |
| Search on device | Typed `insurance` in search | Note still listed via FTS (screenshot `phase1_search.png`) |
| Logs | `adb logcat` filtered for `E/flutter`, `FATAL EXCEPTION`, `Unhandled Exception` | No matches |

- Artifacts in `AI_Notes1/artifacts/`: `phase1_home.png`, `phase1_editor.png`, `phase1_editor_filled.png`, `phase1_notes_list.png`, `phase1_persisted.png`, `phase1_search.png`.
- iOS still unbuilt (requires macOS/Xcode); iOS scaffold/target settings untouched since Phase 0.
- Emulator was driven with adb for smoke testing; no physical device or 4 GB performance check yet.

### Notes, limits, and Phase 2 handoff
- Migration test is the schema v1 smoke test (`user_version=1`, full object list, FK on, FTS triggers) plus file close/reopen persistence; there are no v1→v2 migrations yet. When schema changes, add `MigrationStrategy.onUpgrade`/`from1To2` steps and keep `drift_dev` schema dumps if needed.
- UI never imports Drift tables; widgets use repository/providers only. Keep it that way.
- Export/import uses clipboard dialogs (no file picker dependency added); malformed JSON is rejected without touching data. Outbox payloads contain the local note snapshot for the future sync worker and never leave the device in Phase 1.
- Outbox rows are recorded but never sent; `settings` table exists and is cleared by Delete all local data, while AI mode/voice settings remain in memory only.
- Do not weaken `AppLogger`: no note content, titles, tags, transcripts, emails, tokens, or IDs in logs; whitelisted keys only.
- Do not add `sqlite3_flutter_libs`; keep `package:material_ui/material_ui.dart` imports. Run build_runner with plain `dart run build_runner build`.
- Phase 2 starts from `lib/domain/repositories/notes_repository.dart` + providers (not Drift directly), adds the local rule parser/FAQ matcher and confirmation-gated assistant actions, and updates the Assistant tab placeholder. Do not start Phase 2 before reading this log and the roadmap.
- All project files are under `F:\Opencode_Project1\AI_Notes1`, except the explicitly requested root roadmap copy at `F:\Opencode_Project1\local-ai-notes-roadmap.md` (outside the repo; keep it in sync with `AI_Notes1\local-ai-notes-roadmap.md`).

---

## Repository & Commit Log

- **Remote:** `https://github.com/Amolghayal111/local_ai_notes.git` (private, default branch `main`, owner `Amolghayal111`).
- **Scope:** repo root is `F:\Opencode_Project1\AI_Notes1` — `app/` (Flutter project), `build.md`, `local-ai-notes-roadmap.md`, `artifacts/` (screenshots), `.gitignore`.
- **Ignored:** `app/build/`, `.dart_tool/`, `app/android/.gradle/`, `app/android/.kotlin/`, `local.properties`, keystores, `*.iml`, editor/OS files (see `app/.gitignore`, `app/android/.gitignore`, root `.gitignore`).
- **Tooling:** GitHub CLI at `C:\Program Files\GitHub CLI\gh.exe` (not on PATH in the agent shell — call by full path); auth via `gh auth setup-git` (`credential.https://github.com.helper` points to the gh executable). Repo-local git identity uses the GitHub noreply address.
- **Workflow rule (standing):** after each successful build and test of the app, update `build.md` and commit + push all changes (`git add -A`, commit with a descriptive message, `git push origin main`). Verify with `gh repo view`/`git status` afterwards.

| Date (UTC) | Commit | Summary |
|---|---|---|
| 2026-12-26 | `7ccca56` | Initial commit: Phase 0 foundation + Phase 1 Local Notes MVP (112 files: app, tests, artifacts, roadmap, build.md). |
| 2026-12-26 | `8b69e5d` | `docs`: add GitHub repository link, commit policy, and commit log to `build.md` (plus follow-up log hash fix). |
