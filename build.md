# Local AI Notes — Build Log

**Phase 0:** COMPLETE. **Phase 1:** COMPLETE. **Phase 2:** COMPLETE. **Phase 3:** not started.

- **Project root:** `F:\Opencode_Project1\AI_Notes1`
- **Flutter app:** `F:\Opencode_Project1\AI_Notes1\app` (Android + iOS only)
- **Roadmap copies:** `AI_Notes1\local-ai-notes-roadmap.md` and `F:\Opencode_Project1\local-ai-notes-roadmap.md` (Phase 0–2 checked; original in `C:\Users\Lenovo\.opencode\plan\` untouched)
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

## Phase 2 — Local Assistant (Complete)

**Goal:** deterministic, fully offline assistant with a strict action schema, confirmation-gated mutations, a bundled FAQ matcher, and basic extractive summaries. No voice, LLM, embeddings, cloud, or sync work.

### Delivered
- **Strict action schema** (`lib/domain/assistant/assistant_action.dart`): `create_note`, `update_note`, `append_to_note`, `search_notes`, `delete_note`, `summarize_note`, `dial_phone`, `open_screen`. `fromJson` rejects unknown actions/fields, wrong types, blank/oversized required values, bad phone formats, and unknown screens; `toJson` → `fromJson` (`validated()`) is run again right before execution. Create/update/append/delete/dial require confirmation; delete/dial are marked destructive.
- **Rule parser** (`rule_parser.dart`, deterministic, not a model): greetings, `help`, `faq:`, explicit `faq` phrases, create note (`create/make/add/write/new note`, `note:`), append (colon or "to" phrasings), rename, delete/trash/remove, summarize (incl. `tl;dr`), search/find/look up, open note, open screen (notes/home, assistant, settings, trash, pinned, archived), dial number / `call help`. Bulk-delete phrases (`delete everything/all notes`, `erase all data`, `wipe`, `clear everything`) route to the "delete all data" FAQ and never become a `delete_note` action.
- **Bundled FAQ:** `assets/faq/faq_en.json` (19 authored entries: privacy, storage, offline, backup, import, delete/restore, delete all, pin/archive, tags, search, assistant capabilities, assistant local-only, voice, languages, support, devices, free, summary, dial). `parseFaqCatalog` validates locale/version/fields/duplicate IDs; `FaqMatcher` scores keyword phrases + token overlap. Asset loaded with `cache: false` (provider caches the parsed guide; avoids cross-zone rootBundle cache in tests).
- **Routing order:** rule parser → local FAQ matcher → safe fallback (later phases slot intent model/cloud after the FAQ step). `LocalAssistantService` returns proposals for mutating actions and executes read-only actions (search, summarize, open, FAQ) immediately; note targets come only from active notes with exact/prefix/substring/token matching; ambiguous or missing targets show note cards or an error.
- **Basic summary** (`basic_summarizer.dart`): extractive only — first meaningful sentences (max 3, abbreviations like `Dr.` protected), checkbox/todo/task action lines (max 5), frequent keywords (max 4), word count; never generates new text.
- **Controller** (`assistant_controller.dart`): chat messages + `busy` + `lastUndo`; one pending proposal at a time; new message cancels older pending proposals (`superseded`); cancel changes nothing; confirmed actions re-validate then run through `NotesRepository`; delete is soft-delete with an immediate Undo (`restoreNote`); dial calls injected `PhoneDialer` and reports failure without dialing; stale targets fail safely. Logs only `mode`/`status` metadata (no content/titles/tags/IDs/queries/phone numbers).
- **Assistant UI** (`assistant_page.dart`): header with Offline pill, privacy strip, chat bubbles (FAQ header/question styling, extractive summary styling), quick suggestion chips (Help, Is my data private?, Create note: Grocery list, How do I back up my notes?), input + send, proposal cards showing what will happen with Cancel / Save note / Add text / Save changes / Move to trash / Open dialer, Done/Cancelled/Failed status lines, note result cards with Open + "Show in Notes", and an Undo bar for deletes. Navigation wires open-note, notes views (setting filter view/query/tag), settings, and assistant.
- **Dial config:** `url_launcher ^6.3.3` (BSD-3-Clause) opens `tel:` only after confirmation; `HELP_PHONE_NUMBER` build define (`AppConfig.helpPhoneNumber`, empty by default) drives `call help`; `call help` explains when no helpline is configured. Android manifest declares `<queries>` for `VIEW` + `DIAL` `tel:`.
- **Build tweak:** `android/gradle.properties` sets `kotlin.incremental=false` to avoid a Windows locked Kotlin incremental-cache failure in `url_launcher_android` (`Could not close incremental caches`).
- **Docs:** `docs/phase2-decisions.md` (engine/tier/model/license research decisions + OSS survey + clean-room feature-adoption policy), `THIRD_PARTY_NOTICES.md` (dependency licenses + future-phase candidates), updated `app/README.md`.

### Phase 2 files added/changed (under `app/` unless noted)
| File | Change |
|---|---|
| `lib/domain/assistant/assistant_action.dart` | Strict action schema, wire JSON, validation, confirmation/destructive flags, headings/labels. |
| `lib/domain/assistant/assistant_reply.dart` | Reply kinds, navigation types, note results model. |
| `lib/domain/assistant/rule_parser.dart` | Deterministic command/FAQ parser. |
| `lib/domain/assistant/basic_summarizer.dart` | Extractive summary, action items, keywords, word count. |
| `lib/domain/assistant/faq_item.dart`, `faq_matcher.dart` | FAQ model + keyword/token matcher. |
| `assets/faq/faq_en.json` | Bundled offline FAQ catalog (19 entries). |
| `lib/data/assistant/faq_repository.dart` | Asset loader + strict catalog parser. |
| `lib/core/services/phone_dialer.dart` | `PhoneDialer` interface + `UrlLauncherPhoneDialer` (`tel:` sanitization). |
| `lib/features/assistant/application/local_assistant_service.dart` | Routing + reply formatting + active-note lookup. |
| `lib/features/assistant/application/assistant_state.dart` | Messages, statuses, busy, undo model. |
| `lib/features/assistant/application/assistant_providers.dart` | FAQ repo/matcher, dialer, service providers. |
| `lib/features/assistant/application/assistant_controller.dart` | Chat state, confirm/cancel/undo, action execution, safe logs. |
| `lib/features/assistant/presentation/assistant_page.dart` | Rebuilt chat UI. |
| `lib/core/config/app_config.dart` | `helpPhoneNumber` from `HELP_PHONE_NUMBER`. |
| `pubspec.yaml`, `pubspec.lock` | `url_launcher` + FAQ asset declaration. |
| `android/app/src/main/AndroidManifest.xml` | `<queries>` for `tel:` VIEW/DIAL. |
| `android/gradle.properties` | `kotlin.incremental=false` workaround. |
| `test/domain/assistant/*_test.dart` | Schema, rule parser, FAQ catalog/matcher, summarizer unit tests. |
| `test/features/assistant/local_assistant_service_test.dart` | Routing, FAQ, lookup, dial/help line tests. |
| `test/features/assistant/assistant_controller_test.dart` | Confirm/cancel/undo/supersede/failure/log-safety tests. |
| `test/features/assistant/assistant_flow_test.dart` | Widget flows: FAQ/help/fallback, create, cancel/supersede, append/rename, delete+undo, search/summary/open note, screens, dial/help line. |
| `test/helpers/test_app.dart`, `test/app_shell_test.dart` | Config/dialer overrides, fake dialer, Phase 2 shell assertions. |
| `../docs/phase2-decisions.md`, `../THIRD_PARTY_NOTICES.md` | Engine/tier/license decisions, OSS feature policy, attributions. |
| `README.md` | Updated status/usage for Phase 2. |

### Verification
| Check | Command | Result |
|---|---|---|
| Format | `dart format lib test` | Clean |
| Analyze | `flutter analyze` | **No issues found** |
| Tests | `flutter test` | **114 tests passed** (49 prior + 65 new Phase 2) |
| Android build | `flutter build apk --debug` | Success with `kotlin.incremental=false` → `app/build/app/outputs/flutter-apk/app-debug.apk` |
| On-device smoke | `Medium_Phone`: install, launch, Assistant tab | Offline header/privacy strip/suggestions/input render; no crashes |
| FAQ offline on device | Typed "Is mydata private" (missing space) → Send | Matched bundled FAQ "Is my data private?" and showed the local-only answer with no network |
| Create + confirm on device | Tapped "Create note: Grocery list" suggestion → proposal card → `Save note` | Proposal shown before any write with Cancel/Save; after confirm status `Done`; "Grocery list" appears in Notes |
| Persistence on device | `am force-stop` → relaunch | "Grocery list" and earlier "Doctor visit" still listed |
| Logs | `adb logcat` filtered for `E/flutter`, `FATAL EXCEPTION`, `Unhandled Exception` | No matches |

- Artifacts in `AI_Notes1/artifacts/`: `phase2_home.png`, `phase2_assistant_home.png`, `phase2_assistant_confirm.png`.
- iOS still unbuilt (requires macOS/Xcode); no physical device or 4 GB performance benchmark yet (gate for Phase 3/4 model integration).

### Notes, limits, and Phase 3 handoff
- No voice, model download, embeddings, cloud calls, accounts, or sync code was added; `localModel`, `voice`, `cloudAi`, `sync` flags remain `false` by default. No model files or native inference libraries are bundled.
- Assistant chat history and pending proposals are in memory only; leaving the tab/session clears the conversation. Notes changes go through `NotesRepository` only.
- FAQ matching is keyword/token-based (no embeddings); the extractive summary never invents text. Rule parser and FAQ remain the first offline path after Phase 3+ adds an intent model.
- Keep `AppLogger` metadata-only for assistant events (`mode`, `status`); never log message text, note titles/bodies/tags/IDs, queries, or phone numbers.
- Licensing: features/ideas from other notes apps only; no code from closed-source or AGPL/GPL projects; new runtime dependencies/models must be permissively licensed and recorded in `THIRD_PARTY_NOTICES.md` (see `docs/phase2-decisions.md`).
- Phase 3 (voice) must start from `docs/phase2-decisions.md`: device STT guarded offline first, whisper.cpp (MIT) small as fallback; `whisper_flutter_new` is GPL-3.0 and blocked; models are lazy-downloaded, never bundled; keep `FEATURE_VOICE` off by default. Do not start Phase 3+ without a new go-ahead.
- Keep `package:material_ui/material_ui.dart`, no `sqlite3_flutter_libs`, plain `dart run build_runner build`; all project files stay under `F:\Opencode_Project1\AI_Notes1` (except the requested root roadmap copy and research inputs).

---

## Repository & Commit Log

- **Remote:** `https://github.com/Amolghayal111/local_ai_notes.git` (private, default branch `main`, owner `Amolghayal111`).
- **Scope:** repo root is `F:\Opencode_Project1\AI_Notes1` — `app/` (Flutter project), `docs/` (decision records), `THIRD_PARTY_NOTICES.md`, `build.md`, `local-ai-notes-roadmap.md`, `artifacts/` (screenshots), `.gitignore`.
- **Ignored:** `app/build/`, `.dart_tool/`, `app/android/.gradle/`, `app/android/.kotlin/`, `local.properties`, keystores, `*.iml`, editor/OS files (see `app/.gitignore`, `app/android/.gitignore`, root `.gitignore`).
- **Tooling:** GitHub CLI at `C:\Program Files\GitHub CLI\gh.exe` (not on PATH in the agent shell — call by full path); auth via `gh auth setup-git` (`credential.https://github.com.helper` points to the gh executable). Repo-local git identity uses the GitHub noreply address.
- **Workflow rule (standing):** after each successful build and test of the app, update `build.md` and commit + push all changes (`git add -A`, commit with a descriptive message, `git push origin main`). Verify with `gh repo view`/`git status` afterwards.

| Date (UTC) | Commit | Summary |
|---|---|---|
| 2026-12-26 | `7ccca56` | Initial commit: Phase 0 foundation + Phase 1 Local Notes MVP (112 files: app, tests, artifacts, roadmap, build.md). |
| 2026-12-26 | `8b69e5d` | `docs`: add GitHub repository link, commit policy, and commit log to `build.md` (plus follow-up log hash fix). |
| 2026-12-26 | `9f3fd1b` | `docs`: record commit hash in build.md log. |
| 2026-12-26 | `0d23599` | `feat(assistant)`: Phase 2 local assistant — strict action schema, rule parser, bundled FAQ + keyword matcher, extractive summaries, confirm/cancel/undo/dial flows, rebuilt Assistant UI, `url_launcher`, 65 new tests (114 total), `docs/phase2-decisions.md`, `THIRD_PARTY_NOTICES.md`, roadmap + build log updates. |
