# Local AI Notes — Build Log

**Phase 0:** COMPLETE. **Phase 1:** COMPLETE. **Phase 2:** COMPLETE. **Phase 3:** IMPLEMENTED (Voice MVP; real-device ASR verification pending; model import/URL + info guidance added 2026-12-29). **Phase 4:** IMPLEMENTED (Smart On-Device; real 6 GB-device intent-model check pending). **Phase 5:** IMPLEMENTED (Cloud AI Gateway; production hosting/provider-key/TLS pending — see Phase 5 section below).

- **Project root:** `F:\Opencode_Project1\AI_Notes1`
- **Flutter app:** `F:\Opencode_Project1\AI_Notes1\app` (Android + iOS only)
- **Roadmap copies:** `AI_Notes1\local-ai-notes-roadmap.md` and `F:\Opencode_Project1\local-ai-notes-roadmap.md` (Phase 0–5 checked; Phase 3 implemented with real-device ASR verification pending; Phase 4 implemented with real-device intent-model check pending; Phase 5 implemented with production hosting pending; original in `C:\Users\Lenovo\.opencode\plan\` untouched)
- **Git repository:** `F:\Opencode_Project1\AI_Notes1` (branch `main`, remote `origin` = `https://github.com/Amolghayal111/local_ai_notes.git` — **private** repo under `Amolghayal111`). This file is the checkpoint.
- **Commit policy:** after every successful build + test cycle (`dart format`, `flutter analyze`, `flutter test`, and APK build/smoke when applicable), update this `build.md` and commit + push to `origin/main`.
- **Locked defaults:** offline-first, local-only MVP, no login, English-first, push-to-talk voice, on-demand models. `FEATURE_VOICE` defaults to `true` (owner decision); `FEATURE_LOCAL_MODEL` also defaults to `true` from Phase 4 (opt out with `--dart-define=FEATURE_LOCAL_MODEL=false`) — semantic search is always local, and the downloadable intent model additionally needs the 6 GB-class RAM gate plus an explicit tap. `FEATURE_CLOUD_AI` still defaults `false` (Phase 5 implemented 2027-01-02 behind the flag **plus** a `CLOUD_GATEWAY_URL` build define; without both, cloud sends nothing); `FEATURE_SYNC` still defaults `false` (Phase 6, not started). The in-memory **Voice input** switch is on by default when the flag is enabled; capture only happens while the user holds/taps the talk control.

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

## Phase 3 — Voice MVP (Implemented; real-device ASR verification pending)

**Goal:** push-to-talk dictation on device, editable transcript, save as note, and a lazy model download manager (size/checksum/progress/delete). Exit: dictate → transcript → edit → save works offline; no audio stored or sent. `FEATURE_VOICE` defaults to `true`; every Phase 3 UI/route is still gated by it.

### Delivered
- **ASR runtime:** `whisper_cpp_flutter_plus 0.5.1` (MIT, pinned) wraps whisper.cpp v1.9.2 + ggml + parakeet core (MIT) behind `VoiceTranscriber`; native libs (`libwhisper.so`, `libwhisper_flutter.so`, `libggml*.so`, `libparakeet.so`) build for Android `arm64-v8a` and `armeabi-v7a` only. `WhisperCppTranscriber` loads/unloads the engine, runs transcription with `language: en` or `auto` in `WhisperPerformanceMode.responsive`, forwards progress, and supports in-flight `cancel()`.
- **Model catalog (lazy, never bundled):** `VoiceModelCatalog` with three checksum-pinned models from Hugging Face `ggerganov/whisper.cpp` at revision `5359861c739e955e79d9a303bcbc70fb988958b1` (MIT):
  - `tiny-en` — `ggml-tiny.en.bin`, 77,704,715 B, English, fast (default/first).
  - `base-en` — `ggml-base.en.bin`, 147,964,211 B, English, balanced.
  - `small-multi` — `ggml-small-q5_1.bin`, 190,085,487 B, multilingual incl. Hindi, 5-bit quantized, `languageTag: auto`.
- **Storage/download boundary:** `VoiceModelStore` + `WhisperModelStore` wrap `WhisperModelManager` in app-support `whisper_models/`. Downloads are explicit-tap only, HTTPS, resumable `.part`; SHA-256 is enforced by the plugin downloader and re-verified by `findCatalogModel` before the first load per session. Delete removes the model file and any `.part`; cancelling keeps partial bytes for resume; missing files are safe no-ops.
- **Model manager controller:** `VoiceModelsController` scans installed models on build (size check only; no auto-download), tracks per-model status (`checking/notDownloaded/downloading/deleting/installed/failed`), bytes/percent progress, maps failures to `network` / `checksum` / `storage` / `unknown`, keeps busy entries across refresh, retries failed entries, falls back selection to the first installed model, and removes corrupt files via `reportCorrupt`.
- **Dictation controller:** `VoiceSessionController` state machine `idle → recording → transcribing → review` with notices. Requests mic permission at take start, rejects missing model / denied permission / sub-400 ms takes / silent output, caps takes at 60 s (auto-stop), buffers 16 kHz mono PCM chunks **in memory only** (`List<Float32List>`), clears buffers after transcription/cancel/error/discard, reuses the loaded engine across takes, reloads on model switch, handles vanished files (rescan + `noModel`) and checksum failures (delete + `modelDamaged`), supports cancel during recording or transcription (generation counter ignores late results), and stops the recorder on app pause/hide.
- **Audio privacy by construction:** no audio file, temp file, or upload exists in the capture/transcription path; the only network traffic is a model file download after the user taps Download. Stream teardown is detached so state updates never wait on subscription cancellation.
- **Voice UI (`/voice` tab, `VoicePage`):** privacy banner; "Voice input is off" enable card until the in-memory switch is on; model card (none → Choose a model; ready → name/size/language, Manage, choice chips when >1 installed); hold-to-talk mic (`Listener` down/up/cancel) with tap-to-toggle fallback; live recording duration; determinate transcription progress + Cancel; notice banner with actionable copy and "Open models & downloads" for model problems; review card with suggested title + editable transcript, Discard, Save note (`NotesRepository.createNote` with `source: NoteSource.voice`), "Saved to Notes" SnackBar with **Open** to the note editor.
- **Model manager UI (`/settings/models`, `VoiceModelsPage`):** per-model cards showing name, badge, description, exact bytes, language, `License: MIT · Source: ggerganov/whisper.cpp`, full SHA-256; Download → progress + `NN% · X MB of Y MB` + Cancel; error text + Retry; Installed → Delete with confirmation; deleting the active model unloads the engine. Page/section copy says no model is bundled. Flag-off renders a gated message.
- **Gating/wiring:** `FEATURE_VOICE=false` keeps the original 3-tab shell/indices and the disabled "Soon" Settings tile. `FEATURE_VOICE=true` adds the Voice tab (Notes / Voice / Assistant / Settings) and turns the Settings "On-device models" tile into navigation to `/settings/models`. Voice input switch (in-memory, default off) still gates capture.
- **Permissions/platform:** Android manifest adds `RECORD_AUDIO`, `INTERNET`, optional microphone `uses-feature`; iOS `Info.plist` adds `NSMicrophoneUsageDescription`. No storage permission required (app-private storage). Denied-permission guidance is text-only (no settings-opening plugin).
- **Logging (privacy-safe):** events `voice.permission`, `voice.record`, `voice.transcribe`, `voice.model_download`, `voice.model_select`, `voice.model_delete`, `voice.model_corrupt`, `voice.model_missing`, `voice.note_saved` plus failure events `voice.permission_failed`, `voice.record_failed`, `voice.model_load_failed`, `voice.transcribe_failed`, `voice.model_download_failed`, `voice.model_delete_failed`, `voice.model_corrupt_delete_failed`, `voice.models_scan_failed`, `voice.note_save_failed`. Metadata limited to `feature`, `mode` (catalog model id), `status`, `phase`, `duration_ms`; errors store only runtimeType; no audio, transcripts, note text/titles/tags, IDs, or word counts.
- **Tests:** 45 new tests (5 store/catalog, 11 models controller, 20 session controller/cleanup, 9 widget flows) using new `test/helpers/voice_fakes.dart` (`FakeVoiceModelStore`, `FakeVoiceRecorder`, `FakeVoiceTranscriber`) and updated `pumpTestApp` voice overrides. Store tests perform a real download against a loopback HTTP server (progress, SHA-256 verify/mismatch, resume, delete, corrupt-file rejection). Widget tests drive real pointer down/up on the mic and cover gating, model manager, dictate → edit → save, notices, vanished model, in-flight cancel, and multilingual switch.
- **Docs:** `docs/phase3-decisions.md` (decisions pending sign-off, model catalog + URLs/checksums/licenses, architecture, privacy/logging, permissions, dependency additions, rejected alternatives, verification status, gaps), updated `THIRD_PARTY_NOTICES.md` (plugin + bundled native cores, transitive `http`/`ffi`, dev `crypto`, downloaded-model table with hashes), updated `app/README.md`, both roadmap copies updated, `pubspec.yaml` adds `whisper_cpp_flutter_plus: 0.5.1` and dev `crypto: ^3.0.8` (lock: plugin 0.5.1, http 1.7.0, ffi 2.2.0, crypto 3.0.8).

### Decisions taken (owner sign-off requested — details in `docs/phase3-decisions.md`)
- **ASR path:** whisper.cpp only for this MVP via `whisper_cpp_flutter_plus 0.5.1`; device `SpeechRecognizer` not used because offline/no-network cannot be guaranteed across OEMs. Rejected: `whisper_flutter_new` (GPL-3.0), `whisper_ggml` (LGPL ffmpeg-kit), `sherpa_onnx` (no matching single-file workflow; kept in reserve).
- **Model host/checksums/tiers:** HF `ggerganov/whisper.cpp` pinned to commit `5359861c739e955e79d9a303bcbc70fb988958b1`; three tiers `tiny-en` (default), `base-en`, `small-multi` with the exact bytes/SHA-256 above; UI displays license/source/hash. Confirm HF reachability/mirroring and whether to gate `small-multi` to 6 GB+ devices (currently shown to all with advisory copy).
- **Permissions UX:** denied mic shows guidance to allow access in device settings; no `app_settings`-style plugin added.
- **Privacy default:** no audio retention at all (in-memory PCM only); no recordings/playback feature.
- **Hardware verification:** physical arm64 Android device still needed for real transcription + Dimensity 6300 / 6 GB benchmark (model load/latency/memory, English quality, Hindi WER with `small-multi`). iOS remains unbuilt/unverified (no macOS/Xcode).

### Phase 3 files added/changed (under `app/` unless noted)
| File | Change |
|---|---|
| `lib/features/voice/domain/voice_model.dart` | `VoiceModelSpec` (URL/hash/size/language/license), `VoiceModelCatalog` (3 pinned models), `formatByteSize`. |
| `lib/features/voice/domain/voice_recorder.dart` | `VoiceAudioChunk` + `VoiceRecorder` boundary. |
| `lib/features/voice/domain/voice_transcriber.dart` | `VoiceTranscriber` boundary (`loadModel`, `transcribe`, `cancel`, `unload`). |
| `lib/features/voice/data/plugin_voice_recorder.dart` | `PluginVoiceRecorder` over `WhisperRecorder` (16 kHz, 100 ms chunks, no files). |
| `lib/features/voice/data/whisper_cpp_transcriber.dart` | `WhisperCppTranscriber` over `WhisperEngine`/`WhisperTask` (progress, cancel, dispose). |
| `lib/features/voice/data/voice_model_store.dart` | `VoiceDownloadProgress`, `VoiceModelStore`, `WhisperModelStore` (download/verify/delete/`.part`). |
| `lib/features/voice/application/voice_models_state.dart` | Model status/error enums, entry, state. |
| `lib/features/voice/application/voice_models_controller.dart` | Lazy scan, download/cancel/select/delete/reportCorrupt, safe logs. |
| `lib/features/voice/application/voice_session_state.dart` | Phases, notices with revisions, transcript/duration/progress. |
| `lib/features/voice/application/voice_session_controller.dart` | Dictation state machine, in-memory PCM, cleanup, notices, cancel. |
| `lib/features/voice/application/voice_providers.dart` | Store/recorder/transcriber/controllers providers. |
| `lib/features/voice/presentation/voice_page.dart` | Voice tab UI (enable/model/capture/review/notices) + save-as-note. |
| `lib/features/voice/presentation/voice_models_page.dart` | On-device models UI (metadata/progress/retry/delete confirm/gate). |
| `lib/core/router/app_routes.dart`, `lib/core/router/app_router.dart` | `/voice` shell branch and root `/settings/models` route. |
| `lib/features/shell/presentation/app_shell.dart` | Flag-aware 4-tab vs original 3-tab navigation with index remap. |
| `lib/features/settings/presentation/settings_page.dart` | Live "On-device models" tile when `FEATURE_VOICE` (disabled "Soon" otherwise). |
| `pubspec.yaml`, `pubspec.lock` | `whisper_cpp_flutter_plus: 0.5.1`; dev `crypto: ^3.0.8`. |
| `android/app/src/main/AndroidManifest.xml` | `RECORD_AUDIO`, `INTERNET`, optional microphone feature. |
| `ios/Runner/Info.plist` | `NSMicrophoneUsageDescription`. |
| `test/helpers/voice_fakes.dart` | Fakes for model store, recorder, transcriber. |
| `test/helpers/test_app.dart` | Voice provider overrides in `pumpTestApp`; optional logger sink in harness. |
| `test/features/voice/voice_model_store_test.dart` | Catalog pinning + real loopback-HTTP download/checksum/resume/delete tests (5). |
| `test/features/voice/voice_models_controller_test.dart` | Models controller tests incl. error mapping and log privacy (11). |
| `test/features/voice/voice_session_controller_test.dart` | Session controller, cleanup, cancel, recovery, privacy tests (20). |
| `test/features/voice/voice_flow_test.dart` | Widget flows: gating, model manager, dictate/edit/save, notices, cancel, multilingual (9). |
| `../docs/phase3-decisions.md` | Phase 3 decisions, model catalog, architecture, privacy, gaps. |
| `../THIRD_PARTY_NOTICES.md` | Phase 3 dependencies/native cores/downloaded-model attributions. |
| `../local-ai-notes-roadmap.md`, `../../local-ai-notes-roadmap.md` | Phase 3 bullets checked + status line. |
| `README.md` | Phase 3 status, voice usage, flag, tests, contributor notes. |

### Verification
| Check | Command / action | Result |
|---|---|---|
| Format | `dart format lib test` | Clean |
| Analyze | `flutter analyze` | **No issues found!** |
| Tests | `flutter test` | **159 tests passed** (114 prior + 45 new Phase 3) |
| Android build (default flags) | `flutter build apk --debug` | Success (~18–33 s incremental) → `app/build/app/outputs/flutter-apk/app-debug.apk` |
| Android build (voice on) | `flutter build apk --debug --dart-define=FEATURE_VOICE=true` | Success (36.8 s) |
| APK contents | `tar -tf app-debug.apk`, `aapt2 dump permissions` | `libwhisper.so`, `libwhisper_flutter.so`, `libggml*.so`, `libparakeet.so` under `arm64-v8a` + `armeabi-v7a` only; `INTERNET` + `RECORD_AUDIO` permissions; no model files |
| Emulator smoke — shell/gating | `Medium_Phone` (1080×2400, x86_64), flag-on debug APK | 4 tabs (Notes / Voice / Assistant / Settings); Voice tab shows privacy banner + "Voice input is off" + "Turn on voice input"; enabling shows "No speech model yet"; existing Phase 2 notes still listed |
| Emulator smoke — model manager UI | Settings tile / "Choose a model" → `/settings/models` | Three model cards render full metadata (size/bytes, language, MIT, ggerganov/whisper.cpp, full SHA-256, Not downloaded) |
| Emulator smoke — real model download | Tap Download on Tiny English | Real HF download completed (~70 s); `.part` grew to 24.7 MB then finalized as `files/whisper_models/ggml-tiny.en.bin` of exactly 77,704,715 bytes (no `.part` left); UI → Installed; Voice page → "Speech model ready · Tiny English · 74.1 MB · English only" |
| Emulator smoke — dictation attempt (initial, arm-only libs) | Granted `RECORD_AUDIO` via adb; Start recording → 2 s → Stop & transcribe | Recording UI with timer; "Transcribing on this device… / Starting the speech model…" then graceful notice "Couldn't start the speech model on this device…" (expected: no x86_64 whisper libs); app alive, no crash, no logcat errors |
| Emulator smoke — dictation attempt (x86_64 libs vendored) | Same flow after adding `x86_64` to the plugin's `abiFilters` and rebuilding | **Real on-device transcription succeeded.** Review card rendered with a transcript; "Saved to Notes" snackbar; note appeared in the Notes tab. Emulator mic is silent, so the transcript is placeholder text — accuracy still unverified |
| Emulator smoke — no-audio-files audit | `run-as` find for `*.wav`/`*.pcm`/`*.mp3`/`*.m4a` under app data | **No audio files anywhere**; only `local_ai_notes.sqlite`, `profileInstalled`, and `whisper_models/ggml-tiny.en.bin`; cache dir empty |
| Emulator smoke — delete | Manage → Delete → confirm dialog → Delete | Confirmation dialog shown; model file removed (directory empty); UI → Not downloaded; Voice page → "No speech model yet" |
| Logs | `adb logcat` filtered for `E/flutter`, `FATAL EXCEPTION`, `Unhandled Exception`, `UnsatisfiedLinkError` | No matches |
| Default artifact restored | `flutter build apk --debug` after smoke | Success; final APK matches locked default flags (`FEATURE_VOICE=false`) |

- Artifacts in `AI_Notes1/artifacts/`: `phase3_home.png`, `phase3_voice_off.png`, `phase3_models.png`, `phase3_models_downloading.png`, `phase3_models_installed.png`, `phase3_voice_ready.png`, `phase3_recording.png`, `phase3_transcribing_emu.png`.
- **Not verified yet:** real speech accuracy against spoken audio (the emulator mic is silent, so transcription ran but produced placeholder text), offline airplane-mode end-to-end run, the three-point Dimensity 6300 / 6 GB benchmark including Hindi WER, and iOS build/run (no macOS/Xcode). The no-audio-files audit **is** now verified on device.
- Test-infra gotcha for future phases: under `testWidgets` fake-async, `StreamSubscription.cancel()`'s returned future can stall until `runAsync`; voice controllers therefore detach subscriptions without awaiting teardown (callbacks are already disabled by `_stopRequested`/`_disposed`/generation checks), and `FakeVoiceRecorder.stop()` closes its controller. Widget tests flush fake futures with `pump`/`pumpAndSettle` rather than relying on awaited stream teardown.

### Notes, limits, and Phase 4 handoff
- **Do not start Phase 4+** (embeddings/semantic search, intent model, cloud AI, sync) without explicit owner go-ahead; `FEATURE_LOCAL_MODEL`, `FEATURE_CLOUD_AI`, and `FEATURE_SYNC` are still `false` and unwired.
- **Owner decisions pending:** (1) whisper.cpp-only MVP vs adding device STT; (2) HF as model host / pinned revision / checksums / possible mirror; (3) final model tiers + whether to gate Small Multilingual by RAM; (4) permission-denied UX without a settings-opening plugin; (5) real arm64 device + Hindi samples for transcription verification and benchmark; (6) iOS verification.
- **Verification gate for Phase 4:** run the planned benchmark on a physical device before committing to model tiers; until then the default model is Tiny English and no model is auto-downloaded. Small Multilingual is labeled "Best on 6 GB+ phones" but not runtime-gated.
- Model catalog facts live only in `lib/features/voice/domain/voice_model.dart`; if the upstream commit/sizes/hashes change, update the catalog, the notices table, and the UI copy together. The model manager UI intentionally shows the full SHA-256 and license/source.
- `WhisperModelStore.installedModelIds` compares exact file length for a fast UI scan; real SHA-256 is enforced on download and at first load per session. A corrupted equal-size file is detected at first load, deleted, and reported as `modelDamaged` with a re-download path (tested with fakes).
- `voiceEnabled` remains in memory only (resets to off on app restart) like Phase 0–2 settings; model files persist in app storage until deleted or app data is cleared. `Delete all local data` in Settings does **not** currently delete downloaded models (Phase 3 scope: delete via model manager) — consider folding model cleanup into full-data deletion in a later phase; flag for owner.
- **Plugin dependency:** `whisper_cpp_flutter_plus 0.5.1` resolves from pub.dev (hosted, sha256 pinned in `pubspec.lock`). It bundles unused parakeet/VAD native code and ships arm ABIs only.
- **Emulator limitation (accepted):** an x86_64 emulator without arm translation cannot transcribe and shows `modelUnavailable` gracefully. Transcription was proven on the emulator using a local, gitignored fork that adds `x86_64` to `abiFilters`; that fork is kept outside the repo (`../local_backups/`) purely for local testing and is never committed. Real arm64 devices are unaffected.
- Keep `package:material_ui/material_ui.dart`, no `sqlite3_flutter_libs`, plain `dart run build_runner build`; no GPL/AGPL/LGPL/CC-NC code or models; keep `AppLogger` whitelist-only (no audio/transcripts/note content/IDs).

### Post-Phase-3 update (2026-12-29) — model import/URL side by side, info guidance, TinyASR rejected

- **Two ways to add a model (side by side)** on `/settings/models`: **Import from storage** (system picker, `.bin` only, via new `file_picker 13.6.3` MIT; copy + exact size/SHA-256 verification in `WhisperModelStore.importModel`; mismatches fail with `VoiceModelError.importMismatch` and an explanation) and **Download from URL** (official pinned download per model, plus a "your own URL" card: pick the target catalog model, paste an HTTPS link — HTTP refused in UI — same checksum verification). New `importing` status; picked paths/URLs are never logged (`voice.model_import` / `voice.model_import_failed`, metadata = model id only).
- **Info guidance:** small ⓘ button top-right on both the Voice page and model manager opens one shared dialog (`voice_model_info.dart`, "Which models work?"): the 3 whisper.cpp models that work, "only Small Multilingual understands Hindi", what is rejected (TinyASR `.tzf.gz`, `.safetensors`/`.pt`/`.onnx`, mismatched `.bin`). Voice page model card + each model card show a per-model can/cannot line (`VoiceModelSpec.capabilityLabel` / `supportsHindi`); catalog descriptions updated to say English-only models cannot do Hindi.
- **TinyASR evaluated and rejected** (details in `docs/phase3-decisions.md` §9.2): `TelegramMessenger/TinyASR` English pack `en-es-it-pt.tzf.gz` 32,201,841 B and Hindi pack `hi-mr-ur.tzf.gz` 31,845,582 B are much smaller than Whisper and publish strong Hindi WER (FLEURS 10.4), but they are GPL-3.0-or-later (blocked by the permissive-only policy) and need a Rust Zipformer runtime — not whisper.cpp GGML, no Flutter plugin. Whisper catalog unchanged; revisit only on an owner license-policy change + native FFI + device benchmark.
- **Deps:** `file_picker ^13.6.3` (MIT) added; `crypto 3.0.8` moved dev → dependencies (import verification now uses it at runtime).
- **Verification:** `dart format lib test` clean; `flutter analyze` **No issues found**; `flutter test` **171 tests passed** (12 new: real-file import accept/reject, controller import/custom-URL/log-privacy, widget flows for side-by-side selector, import success/rejection, custom-URL HTTPS validation, info buttons/dialog content, capability lines); `flutter build apk --debug` **success**. Still pending (unchanged from Phase 3): spoken-audio accuracy, offline airplane-mode run, and the Dimensity 6300 / 6 GB + Hindi benchmark on a physical arm64 device; iOS unverified.
- **Emulator verification (2026-12-29, `Medium_Phone` x86_64, debug APK, data preserved across `install -r`):** cold launch OK with previous notes intact; Voice tab shows the re-imported Tiny English as ready with the can/cannot line ("Can: English only. Cannot: Hindi or other languages"); top-right info buttons on **both** Voice and Models pages open the full "Which models work?" dialog; Models page side-by-side **Import from storage** / **Download from URL** switch works both ways (official-download buttons + custom-URL card in URL mode, Import buttons + rejection hint in Import mode); **real import end-to-end**: pushed the exact `ggml-tiny.en.bin` (SHA-256 `921e4cf8…`) to Downloads, deleted the model in-app, re-imported via the system picker → Installed, file back at exactly 77,704,715 bytes; **wrong-file import rejected** (Tiny file picked for Base English → "That file does not match this model… TinyASR (.tzf.gz/.gguf)… will not work", nothing installed); **custom URL**: typed an `http://` link → "Paste a full HTTPS link (starts with https://)." with no download attempted; recording via tap-toggle ran (2.0 s timer) and Stop produced the expected graceful "Couldn't start the speech model on this device" notice on x86_64 (pub.dev plugin is arm-only; app stayed alive); no `*.wav`/`*.pcm`/`*.mp3`/`*.m4a` audio files under app data; logcat clean of `E/flutter`/`FATAL EXCEPTION`/`Unhandled Exception`. Screenshots: `artifacts/phase3_voice_capability.png`, `phase3_model_info.png`, `phase3_models_import_url.png`, `phase3_models_import_mode.png`, `phase3_import_rejected.png`, `phase3_custom_url_error.png`, `phase3_transcribe_x86_notice.png`.
- **Picker cache-copy cleanup (found by the emulator run):** `file_picker` copies each picked file into `cache/file_picker/<uuid>/` and leaves it there, duplicating 74–181 MB per import. `WhisperModelStore.importModel` now deletes that cache copy after every import attempt (success or rejection; files outside the app cache are never touched). First attempt silently failed on device because the plugin reports `/data/data/<pkg>/cache/...` while path_provider reports `/data/user/0/<pkg>/cache/...` — fixed by normalizing the `/data/data/` alias before the prefix check, then re-verified on the emulator (new import's cache copy gone, model Installed, original file in Downloads untouched). The info dialog, import hint, and import-error text now also name `.gguf` packs (next bullet).
- **TinyASR-GGUF evaluated (2026-12-29, `docs/phase3-decisions.md` §9.3):** `amx-community/TinyASR-GGUF` converts 12 TinyASR Zipformer packs to GGUF (`architecture: audiocpp`) for **audio.cpp** (Apache-2.0, main branch only — no release, no Flutter/Android binding). English pack `tinyasr-en-es-it-pt-q4_0.gguf` and Hindi pack `tinyasr-hi-mr-ur-q4_0.gguf` (hi/mr/ur) exist; there is **no single multilingual file** (per-pack, language must be given; the other 26 Zapformer packs are unsupported). The GGUF weights remain **GPL-3.0**, and whisper.cpp cannot load Zipformer/audiocpp tensors despite the `.gguf` container — so this fork **cannot be used in this app** either. Whisper catalog unchanged; revisit only under the §9.2 conditions (owner license-policy change + audio.cpp FFI port + device Hindi benchmark).
- **Phravia strategy adopted (ideas only, clean-room) + optional cleanup implemented (2026-12-29):** Phravia — Voice Dictation (`com.omkar.voiceflow`, Omkar Vahile, closed-source; listing checked via APKPure mirror) publishes an offline multi-engine catalog (Whisper/IndicConformer/Moonshine/Parakeet/Sherpa-ONNX) with optional cleanup/punctuation. Adopted as strategy only (no code/assets): **implemented now** — Settings toggle "Clean up dictation text" (`voiceCleanupEnabled`, default on, in-memory; `settings.voice_cleanup_changed` logged with mode only) gating a rule-based `VoiceSessionController.polishTranscript` stage after the existing basic cleanup (filler-word removal, standalone-i and sentence capitalization, punctuation spacing, final period; Devanagari-safe except the period). **Multi-engine sherpa-ONNX catalog evaluated and gated, not yet linked** — sherpa_onnx 2.0.4 is Apache-2.0 with Android/iOS support, Moonshine is MIT but English-only in sherpa exports, Parakeet TDT 0.6B is CC-BY-4.0 with no Hindi in v2/v3 and heavy for the baseline tier, IndicConformer Hindi exists (MIT originals; sherpa CTC ONNX exports are unverified community conversions) — full table, integration gate (multi-file bundles, `SherpaTranscriber`, APK-size check, Dimensity/Hindi benchmark), and explicit non-adoptions (keyboard/accessibility insertion, Wear OS, BYOK cloud, 91-language claim) in `docs/phase3-decisions.md` §10. Verification: analyze clean, **175 tests passed** (4 new: polish units, cleanup-off session path, toggle widget assertions), debug APK builds, emulator: cleanup toggle renders under Voice input and switches off/on (`artifacts/phase3_cleanup_toggle.png`).

---

## Phase 4 — Smart On-Device (Implemented; real-device intent-model check pending)

**Goal:** semantic FAQ/notes matching offline, plus a small device-gated on-device intent model with deterministic fallback. Exit: no OOM/crash in normal flows on low-RAM devices; fallback works everywhere. Cloud AI (Phase 5) and sync (Phase 6) remain off and untouched.

### Delivered

- **Semantic index** (`lib/domain/search/text_embedding.dart`, `SemanticTextIndex`): TF-IDF over word unigrams/bigrams + character 3/4-grams (cosine), plus `fuzzyCoverages()` — fraction of distinct query tokens whose best normalized-Levenshtein token similarity in a document is >= 0.55. Fully offline, deterministic, no download, script-agnostic (Devanagari works). Deliberately not a neural embedding yet; a future multilingual-e5/ONNX encoder can replace the index behind the same call sites.
- **Notes search fallback** (`DriftNotesRepository`): FTS5 runs first; only when it returns nothing does the fallback rank the same view/tag-filtered rows by fuzzy coverage (strictly more than half the query tokens must fuzzy-match, `> 0.5`), then cosine. Split-term queries ("annual eggs" across two notes) still return nothing (Phase 1 behavior preserved), while typos ("insurence crd") and joined words ("insurancecard") find the intended note.
- **FAQ semantic backstop** (`FaqMatcher`): keyword/question scoring unchanged and still dominant; boosted by `2.0 * cosine + 1.5 * fuzzyCoverage`; semantic-only acceptance at cosine >= 0.45 or coverage >= 0.6. "How do I bakup my notes?" matches the backup FAQ offline (unit-tested).
- **Assistant note lookup fallback** (`LocalAssistantService`): exact token scoring first; on empty, semantic ranking (coverage >= 0.5) over title+body, so "open insurence card note" resolves to the intended note.
- **Router order:** rule parser → FAQ (keyword+semantic) → intent model → fallback. The model is consulted only when rules and FAQ miss; rules/FAQ precedence is tested.
- **Intent model** (`LlamaIntentService` over `llamadart 0.38.0`, MIT): lazily loads the downloaded GGUF, asks for one JSON-schema action (`create_note`/`search_notes`/`dial_phone`/`open_screen`/`none`), type-checks output, re-validates via `AssistantAction.validated()`. Id-free actions only; mutating/external proposals still use the Phase 2 confirmation UI. `enableThinking: false`, `maxTokens: 180`, temp 0, 30 s timeout. Every failure returns `null` = "no proposal", so rules/FAQ/fallback always remain.
- **Model catalog** (`LocalModelCatalog`, pinned, never bundled): `unsloth/Qwen3-0.6B-GGUF` rev `50968a4468ef4233ed78cd7c3de230dd1d61a56b` (Apache-2.0; base Qwen/Qwen3-0.6B), `Qwen3-0.6B-Q4_K_M.gguf`, 396,705,472 B, SHA-256 `ac2d97712095a558e31573f62f466a3f9d93990898b0ec79d7c974c1780d524a` (re-verified via HF tree API 2026-12-31).
- **RAM gate** (`DeviceMemoryProvider`, channel `local_ai_notes/device` → `getTotalMemoryBytes`): Android `MainActivity.kt` via `ActivityManager.MemoryInfo.totalMem`; iOS `AppDelegate.swift` via `ProcessInfo.physicalMemory` (implemented, unexercised — no macOS/Xcode). Download and service construction require >= 5,000,000,000 B detected (nominal 6 GB class); unknown RAM closes the gate. 4 GB devices get semantic search only — the model cannot OOM them.
- **Download store** (`HttpLocalModelStore`): explicit-tap HTTPS into app-support `llm_models/` via `.part`; size+SHA-256 verified before visible-as-installed; mismatch deletes partial + throws `FormatException`; cancel/delete remove both files; `verifiedPathOrNull()` re-checks SHA-256 before load. Loopback-HTTP tests cover progress, rejection, corrupt same-size files, delete.
- **Controller** (`LocalModelController`): checking/gateBlocked/notDownloaded/downloading/installed/failed; no auto-download; cancel cleans partial + ignores late progress (generation counter); errors map network/checksum/storage/unknown with retry.
- **Settings UI** (`_LocalModelTile`, only when `FEATURE_LOCAL_MODEL`): gate message with detected RAM + "Needs 6 GB+" pill; else name/size/license/source, Download, progress + `% · MB of MB` + Cancel, Installed pill + delete-with-confirmation, failed + Retry. Keys: `local_model_tile`, `local_model_download_button`, `local_model_retry_button`, `local_model_cancel_button`, `local_model_delete_button`, `local_model_progress`, `confirm_delete_local_model_button`.
- **Wiring** (`assistant_providers.dart`): `deviceMemoryProvider`, `localModelStoreProvider`, `localModelControllerProvider`, `intentModelServiceProvider` (null unless flag on + gate passes + verified file present). `LocalAssistantService.intentService` exceptions are swallowed to fallback.
- **Flag posture:** `FeatureFlags.localModel` defaults to `true` (`FEATURE_LOCAL_MODEL=false` opts out); `FeatureFlags.disabled` forces false; `AppConfig.preview` all-off.
- **Logging (privacy-safe):** `ai.local_model_download` (started/completed/cancelled, duration_ms), `ai.local_model_download_failed` (status = error kind), `ai.local_model_delete`, `ai.local_model_delete_failed`; metadata `feature`/`mode`/`status`/`phase`/`duration_ms` only. `LlamaIntentService` has no logger — prompts/user text/model output never leave the class.
- **Tests:** 37 new (212 total; was 175): 7 embedding (cosine, typos, joined, Devanagari, coverage majority), 4 repo semantic, 5 real-HTTP store, 8 controller (gate/unknown-RAM/progress/cancel/retry/delete/log-privacy), 9 intent routing (proposals, id-action rejection, failure/null fallback, precedence, semantic FAQ/lookup), 4 widget (gate UI, download→installed→delete, flag-off, typo search). `pumpTestApp` gains memory/store/intent overrides with safe fakes.
- **Docs/deps:** `docs/phase4-decisions.md` (new), `THIRD_PARTY_NOTICES.md` (`llamadart 0.38.0` MIT + `archive`/`dinja`/`image`/`posix` transitives, `http` direct, downloaded-model table), `app/README.md`, both roadmap copies, `pubspec.yaml` (`llamadart ^0.38.0`, `http ^1.7.0`).

### Phase 4 files added/changed (under `app/` unless noted)

| File | Change |
|---|---|
| `lib/domain/search/text_embedding.dart` | New `SemanticTextIndex`: TF-IDF cosine + fuzzy coverage (Levenshtein). |
| `lib/data/repositories/drift_notes_repository.dart` | Semantic fallback in `watchNotes` when FTS finds nothing (coverage > 0.5). |
| `lib/domain/assistant/faq_matcher.dart` | Semantic index (question+keywords+tags); boost + semantic-only acceptance. |
| `lib/features/assistant/application/local_assistant_service.dart` | Intent router step (`_fromIntentAction`, id-free only); semantic lookup fallback. |
| `lib/features/assistant/domain/intent_model_service.dart` | New boundary: `propose(input)`, `dispose()`. |
| `lib/features/assistant/domain/local_model_catalog.dart` | New pinned Qwen3 spec + 5 GB RAM gate constant. |
| `lib/features/assistant/data/llama_intent_service.dart` | New llamadart service: lazy load, JSON-schema output, defensive decode, null-on-any-failure. |
| `lib/features/assistant/data/local_model_store.dart` | New `HttpLocalModelStore`: `.part` download, SHA-256/size verify, delete. |
| `lib/features/assistant/data/device_memory.dart` | New `DeviceMemoryProvider` + method-channel implementation. |
| `lib/features/assistant/application/local_model_state.dart` | New status/error enums + tile state (fraction/percent). |
| `lib/features/assistant/application/local_model_controller.dart` | New gate/download/cancel/delete controller, privacy-safe logs. |
| `lib/features/assistant/application/assistant_providers.dart` | New memory/store/controller/intent providers + service wiring. |
| `lib/features/settings/presentation/settings_page.dart` | `_LocalModelTile` in AI & voice card (flag-gated). |
| `lib/core/config/feature_flags.dart` | `localModel` defaults true; `disabled` forces false; env opt-out. |
| `android/.../MainActivity.kt` | `local_ai_notes/device` channel: `ActivityManager` total RAM. |
| `ios/Runner/AppDelegate.swift` | Same channel via `ProcessInfo.physicalMemory` (unverified on iOS). |
| `pubspec.yaml`, `pubspec.lock` | `llamadart ^0.38.0`, `http ^1.7.0` (+ archive/dinja/image/posix transitives). |
| `test/helpers/local_model_fakes.dart` | Fakes: device memory, model store (controllable stream), intent service. |
| `test/helpers/test_app.dart` | Overrides for the three new providers in `pumpTestApp`. |
| `test/domain/search/text_embedding_test.dart` | New: 7 embedding/coverage tests. |
| `test/data/repositories/semantic_search_test.dart` | New: FTS-first, typo fallback, joined words, empty cases (4). |
| `test/features/assistant/local_model_store_test.dart` | New: loopback-HTTP download/verify/reject/delete (5). |
| `test/features/assistant/local_model_controller_test.dart` | New: gate, progress, cancel, retry, delete, privacy (8). |
| `test/features/assistant/local_model_intent_test.dart` | New: intent routing + semantic FAQ/lookup (9). |
| `test/features/settings/local_model_settings_flow_test.dart` | New: gate UI, download/install/delete, flag-off, typo search (4). |
| `test/core/config/app_config_test.dart` | Defaults expect `localModel` true (disabled false). |
| `../docs/phase4-decisions.md`, `../THIRD_PARTY_NOTICES.md`, `../local-ai-notes-roadmap.md`, `../../local-ai-notes-roadmap.md`, `README.md` | Decisions, attributions, roadmap + README updates. |

### Verification

| Check | Command / action | Result |
|---|---|---|
| Format | `dart format lib test` | Clean |
| Analyze | `flutter analyze` | **No issues found!** |
| Tests | `flutter test` | **212 tests passed** (175 prior + 37 new Phase 4) |
| Android build | `flutter build apk --debug` (default flags) | Success (119.4 s) → `app-debug.apk`, 317.5 MB debug |
| APK contents | `tar -tf app-debug.apk` | `libllamadart.so`/`libllama*.so` (arm64-v8a, armeabi-v7a, x86_64) + whisper libs; **no `.gguf`/model `.bin` bundled** |
| Emulator — shell | `Medium_Phone` x86_64 (guest MemTotal ≈ 4.0 GB), default APK, data preserved | Cold launch OK; 4 default tabs; prior notes intact |
| Emulator — RAM gate | Settings → On-device intent model | "about 4.1 GB RAM … Needs 6 GB+", no Download button (channel read real RAM); `llm_models/` empty |
| Emulator — semantic search | Typed `insurence` in Notes search | Only "Doctor visit / Bring insurance card" shown; screenshot `phase4_semantic_search.png` |
| Emulator — FAQ | Assistant backup question → Send | Offline FAQ card with Export-notes answer (keyboard autocorrected the typed typo before send; typo path is unit-tested) |
| Emulator — fallback | Assistant "flux capacitor banana orbit" → Send | Safe fallback error card, no crash (intent null behind RAM gate) |
| Logs | `adb logcat` filtered `E/flutter`, `FATAL EXCEPTION`, `Unhandled Exception`, `UnsatisfiedLinkError` | No matches |
| File audit | `run-as` listing + find audio/gguf | No audio/gguf anywhere; only sqlite DB, empty `llm_models/`, prior whisper tiny model |

- Artifacts in `AI_Notes1/artifacts/`: `phase4_home.png`, `phase4_settings_gate.png`, `phase4_semantic_search.png`, `phase4_assistant_faq.png`, `phase4_assistant_fallback.png`.
- **Not verified yet:** real intent-model download/inference quality, latency, memory on a physical 6 GB+ phone (emulator correctly blocks the gate); Dimensity 6300 / 4 GB benchmark beyond "gate closed ⇒ semantic only"; iOS build/run (no macOS/Xcode).

### Notes, limits, and Phase 5 handoff

- **Do not start Phase 5+** (cloud gateway, sync) without explicit owner go-ahead; `FEATURE_CLOUD_AI` and `FEATURE_SYNC` remain `false`.
- **Owner decisions pending:** (1) keep `FEATURE_LOCAL_MODEL` default-on after a real-device latency/quality check or default it off; (2) Qwen3-0.6B vs FunctionGemma-style model if proposal quality disappoints; (3) replace TF-IDF index with a downloaded neural embedder (e5-small/ONNX) if real-query quality is insufficient; (4) fold downloaded-model cleanup into Settings → Delete all local data (models currently persist until deleted in their manager pages — same open Phase 3 item); (5) physical-device + iOS verification.
- Semantic limits: grams/Levenshtein handle typos, joined words, script variants, but not meaning (no synonyms — "cheap" won't find "affordable" without shared grams). FTS/keyword scoring runs first, so exact-match behavior is unchanged.
- Coverage is strict majority (`> 0.5`): one-token typo queries need that token to fuzzy-match (coverage 1.0); two-token queries need both tokens in the same note.
- The model can only propose (never execute), sees only the unmatched user message (never note content), and cannot propose delete at all. All proposals keep the Phase 2 confirmation flow.
- Debug APK grew (~237 MB → ~318 MB): llamadart ships llama.cpp libs for all ABIs; release ABI splits carry only the device slice. No weights bundled.
- Keep `package:material_ui/material_ui.dart`, no `sqlite3_flutter_libs`, plain `dart run build_runner build`; permissive licenses only (recorded in `THIRD_PARTY_NOTICES.md`); `AppLogger` whitelist-only (no user text/prompts/model output/note content/paths/URLs).

### Emulator smoke detail (2026-12-31, `Medium_Phone` x86_64)

- **Device:** AVD `hw.ramSize=2048` config, guest `MemTotal ≈ 4,006,180 kB`; the app's RAM channel reported "about 4.1 GB" in Settings, matching `/proc/meminfo` — the gate logic (`>= 5,000,000,000` B) therefore blocked correctly.
- **Install:** `adb install -r` of the default-flag debug APK preserved existing notes (Doctor visit, Grocery list from earlier phases still listed).
- **Cold launch:** 4 tabs by default (Notes / Voice / Assistant / Settings) — first default build where both Voice and the Phase 4 tile are visible without any `--dart-define`.
- **Gate UI:** Settings → *On-device intent model* showed the detected-RAM message and "Needs 6 GB+" pill, with no Download button anywhere in the hierarchy dump.
- **Semantic search:** typing `insurence` (screen captured with the typo still in the field) left only the Doctor visit card; Grocery list was filtered out by the coverage fallback.
- **Assistant FAQ:** backup question answered from the bundled FAQ offline ("Open Settings → Export notes…"); note the emulator keyboard autocorrects typos on space, so the on-device input arrived as "backup" — the uncorrected typo path is covered by `local_model_intent_test.dart`.
- **Assistant fallback:** gibberish input returned the standard "couldn't match" guidance card; no hang while the (absent) intent service was skipped behind the gate.
- **Model files:** `files/llm_models/` exists but is empty; no `.gguf` was downloaded (gate) and none is bundled in the APK.
- **Audio audit:** `find` for `*.wav`/`*.pcm`/`*.mp3`/`*.m4a` under app data returned nothing.
- **Logs:** `adb logcat` filtered for `E/flutter`, `FATAL EXCEPTION`, `Unhandled Exception`, `UnsatisfiedLinkError` — no matches across the whole smoke session.
- **Screenshots:** `phase4_home.png` (4 tabs + notes), `phase4_settings_gate.png` (RAM gate), `phase4_semantic_search.png` (typo search), `phase4_assistant_faq.png`, `phase4_assistant_fallback.png`.
- **Emulator limit (expected):** with < 5 GB RAM the intent model cannot be downloaded or constructed here by design; download→install→infer is covered by fake-store widget/controller tests and the real-HTTP store tests, and still needs a physical 6 GB+ device.

---

### Post-Phase-4 update (2026-12-31) — Assistant FAQ button, model sheet with import/URL + RAM tiers, model summaries, real-phone verification

- **FAQ button (top of Assistant):** small `?` IconButton (`assistant_faq_button`) opens a dialog listing only the bundled saved questions; tapping a question (`faq_item_<id>` ExpansionTile) expands its saved answer. No chat/network in the dialog.
- **Model button + sheet (top of Assistant):** robot IconButton (`assistant_model_button`, only with `FEATURE_LOCAL_MODEL`) opens `_AssistantModelSheet`: detected-RAM line, active model, per-model cards, Import/URL section, and a "Which models work?" info dialog (works: llama.cpp GGUF chat/instruct, Q4_K_M sweet spot, fits RAM with headroom; won't work: whisper `.bin`, `.safetensors`/`.onnx`, embedding/vision/audio GGUFs, oversized models).
- **Catalog tiers by RAM (curated snapshot checked 2026-12-31 via HF tree API):** Qwen3-0.6B Q4_K_M (396,705,472 B, ≥5 GB detected, "Fastest"), Qwen2.5-1.5B-Instruct Q4_K_M (1,117,320,736 B, sha `6a1a2eb6…`, ≥6 GB), Qwen3-1.7B Q4_K_M (1,107,409,472 B, sha `b139949c…`, ≥6 GB, largest fitting badged "Best for your phone"). The app stays offline, so recommendations are baked with a check date rather than fetched daily.
- **Generalized store/controller:** `LocalModelStore` methods take a `LocalModelSpec` (default Qwen3-0.6B); new `importModel` (system picker `.gguf` only via `PluginLocalModelFilePicker`, copies + verifies + deletes picker-cache copy) and `download(url:)` for the `custom` slot (GGUF-magic verified, `InvalidModelFileException` → `LocalModelError.invalidModel`). Controller gains `downloadModel(spec)`, `downloadFromUrl`, `importModel`, per-spec RAM gates, `installedIds`/`activeModelId` state; logs stay metadata-only (URLs/paths never logged). `intentModelServiceProvider` resolves the active installed model and rebuilds when the selection changes.
- **Model summaries + note help offline:** `IntentModelService.summarize(text)` (6,000-char cap, never logged) — the summarize command and model-proposed `summarize_note` actions prefer the on-device summary ("AI summary … (on-device model)"), falling back to extractive. Found on device: the plain `complete()` path and bullet/newline structured prompts returned nothing; the shipped path is structured JSON `{summary}` with a single-paragraph prompt (diagnosed via privacy-safe `ai.summarize_failed`/`ai.intent_failed` type-only logs).
- **Tests:** 229 total passed (was 212; +17: catalog tiers 3, sheet/FAQ widget flows 5, controller per-tier/import/URL/invalid 3, intent summarize routing 3, store custom/import/installedModels 3), `flutter analyze` clean.
- **Real-phone verification (`d4a1481a`, CPH2707, arm64-v8a, ~7.7 GB detected, 1080×2378):** default debug APK installed `-r` (data preserved); Assistant shows FAQ (?) and model (robot) buttons; FAQ dialog expands saved answers; sheet shows "about 7.7 GB RAM", Qwen3-0.6B "Fastest", Qwen3-1.7B "Best for your phone", plus Import/Download-via-URL buttons. **Real download:** tapped Qwen3-0.6B Download over Wi-Fi; `.part` grew to exactly 396,705,472 B, finalized as `files/llm_models/Qwen3-0.6B-Q4_K_M.gguf`; on-device `sha256sum` = `ac2d9771…524a` (matches catalog); sheet shows Installed + "Active: Qwen3 0.6B (Q4)".
- **Real inference:** unmatched request ("kindly remind me to water the plants…") produced a model proposal — but the wrong one: a hallucinated `dial_phone` 1234567890 proposal (deterministic temp 0; screenshot `phone_model_intent.png`). The confirmation flow contained it (no call placed; dialer only opens after confirm). Treat 0.6B proposal quality as weak — the 1.5B/1.7B catalog tiers exist for this. Left unconfirmed/cancelled in later tests.
- **Real summarization:** created note "Clinic reminder" on-device, then "summarize Clinic reminder" returned the model summary ("AI summary of "Clinic reminder" (on-device model)" + paragraph with Friday checkup, insurance card, blood test, confirm call) — screenshot `phone_ai_summary.png`. Extractive fallback confirmed working earlier in the session.
- Artifacts: `phone_home.png`, `phone_faq_dialog.png`, `phone_faq_answer.png`, `phone_model_sheet.png`, `phone_model_installed.png`, `phone_model_import_url.png`, `phone_model_intent.png`, `phone_ai_summary.png`. Wi-Fi was temporarily enabled on the loaner test phone for the download and restored off afterwards; the downloaded model and test note remain on the device (delete via the sheet if unwanted).

---

### Update (2026-12-31) — Settings stacked model pages, 10-second Assistant suggestions, developer card (real-phone verified)

- **Settings → Models & downloads** now stacks **Speech model** (`/settings/models`, unchanged voice manager) directly above **Chat model** (`/settings/chat-models`, new `ChatModelsPage` reusing `AssistantModelSheet` as a full page). The old inline intent-model tile in the AI & voice card was removed (one manager, two entry points: Assistant sheet + Settings page).
- **Assistant suggestion chips** (Help / Is my data private? / Create note… / backing-up tip) now show only for the first **10 seconds** after the Assistant page appears, then hide (`_suggestionsVisibleFor` timer; input unaffected).
- **Developer card** (Settings, below About): `@Amolghayal111`, `github.com/Amolghayal111`, app name/version/info, **Help · Contact developer** button (opens the public GitHub profile in the browser — the repo is private, so its issues page 404s signed-out; verified on device) and **GitHub repository** button. Links open externally via `url_launcher` with in-app failure notice; URLs are never logged.
- **Tests:** 232 total passed (suggestions-hide, stacked-tiles/chat-page flow, developer card/help tap safety, retitled Speech tile flows), `flutter analyze` clean.
- **Real-phone verification (`d4a1481a`):** Settings shows Speech model above Chat model above About/Developer; Chat model page opens with the full manager (7.7 GB detected); Help button opened the public GitHub profile in Chrome (no 404); suggestion chips visible immediately on Assistant and gone after 10 s. Screenshots: `phone_settings_models.png`, `phone_chat_model_page.png`, `phone_developer_card.png`, `phone_suggestions_before.png`, `phone_suggestions_after.png`.
- Note: when checked, the previously downloaded Qwen3-0.6B file was no longer present in `files/llm_models/` (only a 7 KB `.part` dated 18:04 remained) — consistent with the model having been deleted during manual exploration between sessions; the chat page correctly showed Download again. No re-download was performed.

---

### Update (2026-12-31) — Tab haptics + ringer-aware completion feedback, Notesmith primary chat model, public repo + root README

- **Tab vibration:** every bottom-navigation tap (Notes/Voice/Assistant/Settings) fires a 20 ms haptic via the `local_ai_notes/device` channel (`vibrateShort`).
- **Completion feedback:** when a speech model finishes downloading/importing, transcription returns a transcript, a chat model finishes downloading/importing, or intent/summary generation returns a result, the app plays a 70 ms vibration + short notification “ting” — **ringer-aware natively on Android** (silent → nothing, vibrate → vibration only, normal → vibration + ting). iOS always vibrates + plays a system sound (no public ringer-mode API; documented limitation). Wired in `AppShell`, `VoiceSessionController`, `VoiceModelsController`, `LocalModelController`, and `LlamaIntentService`; covered by fake-feedback widget tests.
- **Notesmith is now the primary chat model:** `JayKayDude/Notesmith-Lite-1.7B-GGUF` Q4_K_M (1,099,627,776 B, SHA-256 `c78b915d…`, rev `d79b7278…`, LFM Open License v1.0) is `LocalModelCatalog.intentModel` (default download, “Primary for notes” badge, ≥6 GB tier); Qwen3-0.6B stays as the fastest tier. **Verified on the real phone:** downloaded on-device (exact size + SHA-256 on device), llamadart loads the LFM3 GGUF, and “summarize Clinic reminder” returned an AI summary via Notesmith (screenshot `phone_notesmith_summary.png`); no `ai.summarize_failed` logs.
- **Roadmap models section:** both roadmap copies now carry the owner-researched candidate tables (notes-specialized: Notesmith, slim-summary-tiny, SummLlama3.2-3B, Llama-Chat-Summary-3.2-3B, llama32-1b-xsum-summarizer, Falconsai/text_summarization; general: Qwen3 1.7B, Gemma 3 1B, Llama 3.2 1B, LFM2.5 1.2B, SmolLM2 1.7B, Qwen3.5 0.8B, Qwen2.5 1.5B, LFM2 700M, Qwen2.5 0.5B, Gemma 2 2B) with a verify-before-adopt policy (pinned revision/size/SHA/license per catalog entry).
- **Repo is now public** (`gh repo edit --visibility public`, verified PUBLIC): the Settings Help button now opens repo issues (previously the public profile, because private-repo issues 404 signed-out — found on device).
- **Root `README.md`** added: app overview, feature tour, screenshots (`artifacts/phone_*.png`, `phase3_*`), model/privacy tables, build commands and flags, phase status, license pointers.
- **Tests:** 233 total passed, `flutter analyze` clean. On-device tab haptics ran without channel errors in logcat; completion ting/vibration is native-side (ringer-mode logic in `MainActivity.kt`) and cannot be heard remotely — path exercised by the Notesmith download + summary completions above. Wi-Fi was re-enabled for the download test and restored off afterwards; the Notesmith model remains on the device.

---

### Update (2027-01-01) — Voice title fix, working vibration/ting (VIBRATE permission was missing), completion notifications, GitHub release

- **Voice title fix (primary):** dictated text now goes into the **note body only**; the title field stays empty with an “Add a title” hint (speech never auto-fills it). Saving without a title opens an “Add a title” prompt dialog instead of saving untitled. **Secondary split:** saying “Title: X. Note: Y” (also “title is…”, “notes:…”) parses into the title and body fields.
- **Vibration root cause fixed:** the manifest was missing `VIBRATE`, so every native vibration threw. Added `VIBRATE` (+ `POST_NOTIFICATIONS`) permissions; native feedback now logs its ringer-mode branch (`AINotesFeedback`), tab taps are 40 ms, completions 120 ms; silent → nothing, vibrate → vibration only, normal → vibration + notification ting (Android). iOS limitation unchanged (no public ringer API).
- **Notification module:** new `AppNotifications` service (method channel). Android posts `NotificationManager` notifications (low-importance “Model results” channel, big-text preview, tap opens app, Android 13+ permission requested natively); iOS posts via `UNUserNotificationCenter` (unverified here). Notifications fire on transcription success, speech/chat model download+import completion, and chat generation/summary results — including when the user has left the app (process alive in background). Previews are capped at 100 chars.
- **Real-phone verification (`d4a1481a`):** tab taps logged `AINotesFeedback: vibrate 40ms` ×3 (permission fix works). Foreground summarize: FGS started, completion logged `completion feedback: vibrate mode` + `vibrate 120ms` (phone was in vibrate mode), notification posted (“AI summary ready”, channel `model_completion`, permission granted → importance DEFAULT/userSet). **Background test passed:** sent “summarize Clinic reminder”, pressed Home immediately; with the foreground service the work completed while backgrounded and the shade showed “AI summary ready — Just now” (`phone_background_notification.png`). Silent/normal branches share the same native `when` with per-branch logs (vibrate branch proven on device; QS-tile cycling could not be driven reliably via adb on ColorOS, so silent/normal were code-reviewed, not device-switched). Voice title behavior is covered by widget tests (dictation needs a live mic/speech, not injectable via adb). Wi-Fi restored off afterwards.
- **Release:** v1.0.0 GitHub Release published with the debug APK attached (see commit log).

---

- **Release signing (2027-01-01):** personal keystore generated locally (`android/app/upload-keystore.jks` + `android/key.properties`, both gitignored — passwords exist only in the local `key.properties`; **back them up, losing them breaks update signing**). `build.gradle.kts` reads `key.properties` when present and falls back to debug signing otherwise, so the repo still builds anywhere. Release APK built (199.4 MB), signature verified with `apksigner` (DN `CN=Amolghayal111, O=Local AI Notes, C=IN`, SHA-256 `DC:F8:9F:5D:…:11:C6`), smoke-launched on the emulator (fresh install after signature-mismatch uninstall of the old debug build). Uploaded to the v1.0.0 GitHub Release **alongside** the debug APK; release notes updated with both assets + fingerprint. Debug/release certs differ, so switching APKs on a device requires uninstall first (export notes JSON to migrate).
- **Size-trimmed release variants (2027-01-01):** `--analyze-size` proved **no model is bundled** (assets 131 KB; arm64 native libs ≈89 MB dominate — llama.cpp/whisper.cpp/Flutter engine per ABI — Dart AOT ≈9 MB). Enabled R8 `minifyEnabled` + `shrinkResources` and built with `--obfuscate --split-debug-info=build/symbols` (this Flutter version has no `--strip` CLI flag; prebuilt plugin ELFs still carry DWARF, Dart symbols are split out): universal release 194.8 MB, **arm64 split 88.4 MB**, x86_64 split 86.2 MB, armeabi-v7a split 21.2 MB (no llamadart 32-bit libs — chat falls back gracefully there). All four verified with `apksigner` (same personal cert); x86_64 split smoke-launched on the emulator after fresh install (navigation OK, logcat clean; screenshot `release_split_smoke.png`). All variants + `local-ai-notes-v1.0.0-symbols.zip` uploaded to the v1.0.0 release (universal asset clobbered with the obfuscated build); release notes updated with the asset table.

---

### Update (2027-01-01) — Encrypted notes DB, file backup save/import, update checks, permissions manager, workspace cleanup

- **Notes encrypted at rest:** the Drift/SQLite file now uses the SQLCipher 4 build of `package:sqlite3` (build hook `source: sqlcipher4` in pubspec) with a random 32-byte key stored in `flutter_secure_storage`. Existing plaintext databases migrate in place on first open (`sqlcipher_export`, verified before swap; host migration test + emulator upgrade test: header changed from `SQLite format 3` to ciphertext, note intact after relaunch). If secure storage is unavailable the app falls back to a plain file rather than failing to start. In-memory test DBs unaffected. `sqlcipher_flutter_libs` was tried first and removed (0.7 is a no-op shim for sqlite3 3.x).
- **Backup JSON as files:** Export now saves `local-ai-notes-backup.json` through the system save dialog (copy-to-clipboard dialog remains the fallback when the save is cancelled/unavailable); Import dialog gained **Import from JSON file** (system picker, `.json`) alongside paste. New `BackupFilePicker` interface + plugin impl, faked in tests.
- **App updates (Settings → App updates):** manual *Check for updates* against the GitHub Releases API (now that the repo is public), **auto-check on startup** checkbox (on by default) and **install automatically** checkbox (off by default; downloads the matching-ABI release APK and opens the installer — Android still confirms). New `AppUpdateService` + native `installApk` (FileProvider) + `getAbi`; startup check runs once from the app root. Settings switches are in-memory like existing settings (reset on restart).
- **Phone & permissions (Settings):** one container listing every permission the app uses — Microphone, Notifications, Install updates, Vibration, Internet — each with live Granted/Not granted status. **Grant** requests runtime permissions in place; **Revoke** (and Install-updates in either state) opens system app settings. Statuses refresh on return/resume. Native bridge hardened after emulator testing (`canRequestPackageInstalls()` can throw a RemoteException there — each check is now isolated).
- **Cleanup:** repo went **13.15 GB → 0.31 GB**. Deleted `app/build` (10.8 GB), `app/.dart_tool` (2.4 GB), the stale vendored `app/third_party/` whisper fork (194 MB, untracked, hosted plugin is used), and Gradle caches. Kept locally (gitignored `release_apk/`): only the latest **universal release APK (204.1 MB)** and **arm64 split (91.5 MB)** built from current code. After cleanup, `flutter pub get` + `flutter analyze` + tests were re-run green to prove out-of-box health, then `flutter clean` again to leave the tree lean. Signing keystore/`key.properties` untouched.
- **Tests:** 241 total passed, analyze clean. Emulator-verified: encryption migration with data preserved, permissions statuses (Vibration/Internet Granted; microphone Grant → system dialog → Granted/Revoke flip). The real phone was disconnected mid-session, so the on-device pass used the emulator; re-check on `d4a1481a` when reconnected (debug-signed install preserves data either way).

---

## Phase 5 — Cloud AI Gateway (Implemented; production hosting pending)

**Goal:** opt-in cloud AI behind the owner's own gateway — FastAPI backend (auth, rate limits, credits, provider routing), PII redaction + short-TTL rehydrate, consent UI, credit ledger, trial, usage screen. Exit: opt-in cloud works; only selected text sent; credits/trial enforced. Owner decisions at phase start: email-OTP auth, generic OpenAI-compatible provider adapter, trial+free quota with **no payments yet**, backend in `AI_Notes1/backend/`, client flag default **off**. Sync (Phase 6) not started.

### Delivered
- **Backend** (`backend/gateway/`, FastAPI + SQLAlchemy 2): email OTP (6-digit, HMAC-hashed, 10-min TTL, 5 attempts, per-email/IP limits), HS256 JWT access tokens (stdlib), rotating hashed refresh tokens with family revocation on reuse; credits (free 100/mo lazy grant + one-time 1,000-credit/30-day trial, summarize 2/5/10 by length, completion 1/2, charged **only on provider success**) in a metadata-only `credit_ledger`; per-user AI rate limit 30/min (in-process, Redis counters when `REDIS_URL` set); admin grant endpoint (`X-Admin-Key`) as the no-payments top-up path. Postgres via `DATABASE_URL` in prod (`psycopg` v3), SQLite in dev; `Dockerfile` + `docker-compose.yml` (optional Redis profile). Prod startup refuses missing `JWT_SECRET`/SMTP.
- **Redaction** (`backend/gateway/redaction.py`): email, intl/Indian phones, PAN, Aadhaar, IFSC, Luhn-valid cards → `<<TYPE_n>>` placeholders **before** the provider call (cards checked before Aadhaar; Luhn guard); mapping in-memory per request, discarded after rehydration (120 s TTL). Never persisted/logged.
- **Provider routing** (`providers.py`): `PROVIDER_MODE=openai|mock|auto` — OpenAI-compatible `/chat/completions` adapter (DeepSeek default `deepseek-chat`, keys server-env only) plus a deterministic mock echo for dev/tests that proves redaction. App never calls providers directly.
- **Mailer** (`mailer.py`): real SMTP in prod; dev console mailer logs the OTP (dev only — prod config validation requires SMTP).
- **Client gating (belt and braces):** `FEATURE_CLOUD_AI` (still default `false`) **and** `CLOUD_GATEWAY_URL` define must both be set or `cloudGatewayClientProvider` is null and nothing can send. Signed-in status + consent additionally required client-side; gateway independently returns 403 without consent.
- **Client feature** (`app/lib/features/cloud/`): `CloudGatewayClient` boundary + wire models, `HttpCloudGatewayClient` (status→error-kind mapping, 30 s timeout), `SecureCloudTokenStore` (session in `flutter_secure_storage`, key `cloud_session_v1`), `CloudController` (OTP request/verify, sign-out, consent grant/withdraw, usage reload, summarize; logs `cloud.*` with `status`/`mode` only — never email/text/tokens/results), and `CloudPage` at `/settings/cloud` (email + code fields with `cloud_*` keys, consent switch, balance/trial line, usage ledger list, last-result card). Settings cloud tile now navigates when the flag is on.
- **Assistant step 4:** router is rules → FAQ → on-device model → **cloud summarizer** → extractive fallback (`CloudNoteSummarizer` port + `GatewayCloudSummarizer` adapter; consent-gated, failures fall back silently, only the chosen note's title+body is sent).
- **DB schema v2:** metadata-only `usage_ledger` table (reason/creditsDelta/balanceAfter/createdAt) via v1→v2 migration; `Delete all local data` clears it; `AppDatabase.currentSchemaVersion = 2` (v1 constant retained). Drift code regenerated with plain `dart run build_runner build`.
- **Docs:** `docs/phase5-decisions.md`, `backend/README.md` (+ `.env.example`, `.gitignore` with `!.env.example` negation), both roadmap copies (Phase 5 checked), `THIRD_PARTY_NOTICES.md` backend deps, app/root README status lines.

### Verification
| Check | Result |
|---|---|
| Backend tests | **13 passed** (`pytest`: redaction units incl. card/Aadhaar/Luhn, OTP trial+free=1100, consent 403, summarize charge+redact→rehydrate via mock, refresh rotation/reuse family revoke, admin key, provider-failure-charges-0, credit cost tables) |
| Live gateway smoke | uvicorn (dev, SQLite, mock provider): `/health` ok → OTP request → code from console mailer → verify (balance 1100) → consent on → summarize sends redacted text, reply rehydrated (email/PAN restored only to user), charged 2 → balance 1098. **Caught + fixed:** ASGI `app` was a lazy `None` placeholder uvicorn cannot call → eager `create_app()` |
| Dart tests | **264 passed** (241 prior + 23 new: wire models, controller OTP/consent/sign-out/restore/failure, HTTP status→error mapping via MockClient, assistant cloud-step routing + `GatewayCloudSummarizer` consent gate, Cloud page widget flows flag-off/unconfigured/OTP/consent-toggle, schema v2) |
| Analyze / APK | `flutter analyze` **No issues found**; `flutter build apk --debug` success |
| Logs | No email/note text/tokens/results in client or server logs (metadata only, by construction + log-privacy assertions) |

### Phase 5 files added/changed
| File | Change |
|---|---|
| `backend/gateway/{__init__,config,models,security,redaction,credits,providers,mailer,rates,main}.py` | Gateway: config, SQLAlchemy models (users/OTPs/refresh/ledger), JWT+hashing, redaction, credits, provider adapters, mailer, rate limiter, all `/v1/*` endpoints |
| `backend/{requirements.txt,requirements-dev.txt,Dockerfile,docker-compose.yml,.env.example,.gitignore,README.md}` | Deps (incl. `psycopg[binary]`, `redis`), Docker prod shape, env template, operator docs |
| `backend/tests/{conftest,test_redaction,test_credits,test_gateway_flow}.py` | 13 tests (TestClient + capturing mailer + mock provider) |
| `app/lib/features/cloud/domain/cloud_gateway.dart` | Wire models, error kinds, `CloudGatewayClient` boundary |
| `app/lib/features/cloud/data/{http_cloud_gateway_client,cloud_token_store}.dart` | HTTP client + secure-storage session store |
| `app/lib/features/cloud/application/{cloud_state,cloud_controller,cloud_providers,cloud_assistant_summarizer}.dart` | State, controller, providers (flag+URL gated), assistant adapter |
| `app/lib/features/cloud/presentation/cloud_page.dart` | Settings → Cloud AI page (OTP, consent, usage) |
| `app/lib/features/assistant/domain/cloud_note_summarizer.dart` | Assistant-side port |
| `app/lib/features/assistant/application/{local_assistant_service,assistant_providers}.dart` | Cloud step after on-device model; `cloudSummarizerProvider` |
| `app/lib/core/config/app_config.dart` | `cloudGatewayUrl` (`CLOUD_GATEWAY_URL`) + `cloudConfigured` |
| `app/lib/core/router/{app_routes,app_router}.dart` | `/settings/cloud` root route |
| `app/lib/features/settings/presentation/settings_page.dart` | Cloud tile navigates when flag on |
| `app/lib/data/db/app_database.dart` (+`.g.dart`) | Schema v2 `usage_ledger` + migration |
| `app/lib/data/repositories/drift_notes_repository.dart` | Delete-all also clears `usage_ledger` |
| `app/test/helpers/{cloud_fakes,test_app}.dart`, `app/test/features/cloud/*_test.dart`, `app/test/data/db/app_database_test.dart`, `app/test/app_shell_test.dart` | Fakes, harness overrides, 23 new tests, schema-v2 + tile-copy updates |
| `docs/phase5-decisions.md`, `backend/README.md`, both roadmap copies, `THIRD_PARTY_NOTICES.md`, `README.md`, `app/README.md` | Phase 5 docs/status |

### Notes, limits, and Phase 6 handoff
- **Do not start Phase 6** (sync) without explicit owner go-ahead; `FEATURE_SYNC` remains `false`.
- **Production blockers (owner):** real `PROVIDER_API_KEY` + hosting/TLS domain, SMTP credentials, long random `JWT_SECRET`/`ADMIN_API_KEY`, Postgres volume/backups; provider DPA/ZDR review before real user text (roadmap §8); privacy policy (Phase 7).
- **Payments deferred:** credits come from trial/free/admin grants only; Razorpay/subscriptions are a follow-up (ledger + admin endpoint already shaped for it).
- Cloud *chat* (`/v1/ai/complete`) exists server+client-interface but the assistant wires only cloud summaries in this cut.
- Compose Postgres/Redis path config-checked, not booted here (SQLite dev path is tested); iOS unverified.
- Keep `package:material_ui/material_ui.dart`, no `sqlite3_flutter_libs`, plain `dart run build_runner build`; permissive licenses only; `AppLogger` whitelist-only (no emails/note text/tokens/results/URLs/paths).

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
| 2026-12-27 | `94725ab` | `feat(voice)`: Phase 3 Voice MVP — push-to-talk dictation, on-device whisper.cpp ASR via `whisper_cpp_flutter_plus 0.5.1`, in-memory PCM capture, transcript editor + save as note, lazy SHA-256 model download manager (`tiny-en`, `base-en`, `small-multi`), flag-gated Voice tab and `/settings/models`, permissions, 45 new tests (159 total), `docs/phase3-decisions.md`, notices/README/roadmap/build log updates, emulator smoke screenshots. |
| 2026-12-29 | `de476d5` | `feat(voice)`: side-by-side Import-from-storage / Download-from-URL model options (verified import via `file_picker`, custom HTTPS URL download), top-right info dialog + per-model can/cannot guidance on Voice and models pages, TinyASR compared and rejected (GPL-3.0 + Rust runtime, not whisper.cpp), 12 new tests (171 total), analyze clean, debug APK builds. |
| 2026-12-29 | `f8ec32f` | `feat(voice)`: emulator-verified import/URL/info flows (real import + wrong-file rejection + HTTPS refusal + graceful x86_64 mic notice, screenshots in `artifacts/`), picker cache-copy cleanup with Android `/data/data` vs `/data/user/0` alias fix, TinyASR-GGUF (`amx-community`, audio.cpp) evaluated and rejected (GPL-3.0 Zipformer weights, not whisper.cpp); `build.md` + `docs/phase3-decisions.md` §9.3–9.4 + notices/README updated. |
| 2026-12-29 | `8381674` | `feat(voice)`: Phravia strategy adopted clean-room (ideas only) — optional rule-based text cleanup/punctuation toggle (default on, emulator-verified) implemented; sherpa-ONNX multi-engine families (Moonshine/Parakeet/IndicConformer) evaluated with licenses/Hindi/heaviness and gated on multi-file bundles + device benchmark (`docs/phase3-decisions.md` §10); 175 tests, analyze clean, APK builds. |
| 2026-12-31 | `7d1a4b7` | `feat(assistant)`: Phase 4 Smart On-Device — TF-IDF + fuzzy-token semantic index behind FTS/keyword in notes search, FAQ matching, and assistant note lookup (typos/joined words/Devanagari, coverage-majority rule); RAM-gated (≥5 GB detected) Qwen3-0.6B Q4_K_M intent model via `llamadart 0.38.0` (explicit SHA-256-verified download, schema-validated id-free proposals through confirmation UI, null-on-failure fallback), `FEATURE_LOCAL_MODEL` default on, Android/iOS RAM platform channel, 37 new tests (212 total), `docs/phase4-decisions.md`, notices/README/roadmaps updated, 102-line Phase 4 section in `build.md`, emulator-verified (gate shows 4.1 GB detected, typo search, FAQ, fallback; screenshots `artifacts/phase4_*.png`). |
| 2026-12-31 | `7356d87` | `feat(assistant)`: Assistant FAQ button (saved Q&A dialog only) + AI-model sheet (detected-RAM line, Active model, RAM-tiered catalog Qwen3-0.6B/Qwen2.5-1.5B/Qwen3-1.7B with Best-for-your-phone/Fastest badges, Import from storage + Download via HTTPS URL for any GGUF with GGUF-magic verification, "Which models work?" info), generalized per-spec store/controller, model-powered note summaries (`summarize` structured-JSON, single-paragraph prompt) with extractive fallback; 229 tests, analyze clean; **real-phone verified** on CPH2707 (`d4a1481a`, arm64, 7.7 GB): FAQ answers expand, sheet tiers correct, Qwen3-0.6B downloaded on-device (396,705,472 B, SHA-256 `ac2d9771…` verified on device), intent proposal produced (0.6B hallucinated a dial action for a reminder request — confirmation contained it, no call placed), AI summary of a created note returned on-device; screenshots `artifacts/phone_*.png`. |
| 2026-12-31 | `4cfb396` | `feat(settings)`: Settings Models & downloads now stacks Speech model (`/settings/models`) above Chat model (new `/settings/chat-models` page reusing the Assistant model sheet; old inline intent tile removed); Assistant suggestion chips auto-hide after 10 seconds; Developer card in Settings (`@Amolghayal111`, github.com/Amolghayal111, app info) with Help · Contact developer (public GitHub profile — private-repo issues 404 signed-out) + GitHub repository buttons via `url_launcher`; 232 tests, analyze clean; **real-phone verified** on `d4a1481a` (tiles stacked, chat page opens 7.7 GB, Help opens profile in Chrome, chips gone after 10 s; screenshots `phone_settings_models/chat_model_page/developer_card/suggestions_before/after.png`). |
| 2026-12-31 | `d433c40` | `feat(feedback+models)`: 20 ms haptic on every bottom-tab tap; ringer-aware completion feedback (silent→nothing, vibrate→vibrate, normal→vibrate+notification ting; native Android `AudioManager` + iOS documented limitation) on speech/chat model download+import completion, transcription success, and generation results; **Notesmith-Lite-1.7B Q4_K_M is now the primary chat model** (pinned rev `d79b7278…`, SHA-256 `c78b915d…`, LFM Open License v1.0 recorded; Qwen3-0.6B stays fastest tier); owner-researched candidate-model tables added to both roadmap copies; repo made **public** (Help now opens repo issues); root `README.md` with screenshots; 233 tests, analyze clean; **real-phone verified** on `d4a1481a`: Notesmith downloaded on-device (exact size/SHA-256), llamadart loads LFM3 and summarized “Clinic reminder” on-device (`phone_notesmith_summary.png`), tab taps ran channel-clean. |
| 2027-01-01 | `fa39301` | `fix(voice+feedback)`: dictated text goes to the note **body only** (title never auto-filled; “Add a title” prompt dialog on save without one; spoken “Title: … Note: …” markers split fields); **missing `VIBRATE` permission fixed** (root cause of dead vibration) + `POST_NOTIFICATIONS`, robust native feedback with per-branch logs (silent/vibrate/normal), stronger 40 ms tab / 120 ms completion pulses; **notification module + foreground-service model-work sessions** so transcription/generation/download completions post notifications even when the app is backgrounded (Android; iOS best-effort); 235 tests, analyze clean; **real-phone verified** on `d4a1481a` (tab haptics + vibrate-mode completion logged, background summarize posted “AI summary ready” via FGS — `phone_background_notification.png`). **GitHub Release v1.0.0 published with `local-ai-notes-v1.0.0-debug.apk` attached.** |
| 2027-01-01 | `d52af8c` | `build(release)`: personal release signing — developer keystore generated locally (`android/key.properties` + `upload-keystore.jks`, gitignored, never committed), `build.gradle.kts` signs release builds from `key.properties` with debug fallback when absent; signed `app-release.apk` (199.4 MB) verified with `apksigner` (`CN=Amolghayal111`, SHA-256 `DC:F8:9F:5D:…:11:C6`), smoke-launched on emulator, and uploaded to the v1.0.0 GitHub Release **alongside the debug APK**; release notes + README/build.md signing docs updated. |
| 2027-01-01 | `98895ba` | `build(release)`: size-trimmed variants — `--analyze-size` proved no bundled model (assets 131 KB; arm64 native libs ≈89 MB dominate, Dart AOT ≈9 MB); R8 `minifyEnabled` + `shrinkResources` enabled, builds obfuscated (`--obfuscate --split-debug-info=build/symbols`): **arm64 split 88.4 MB, x86_64 split 86.2 MB, armeabi-v7a split 21.2 MB** (no 32-bit llamadart libs — chat falls back gracefully), universal release 194.8 MB; all signed with the owner key (apksigner-verified), x86_64 split smoke-launched on emulator; all APKs + symbols zip uploaded to the v1.0.0 GitHub Release (universal clobbered with obfuscated build), release notes updated with asset table. |
| 2027-01-01 | `fac4387` | `feat(security+settings)`: SQLCipher-encrypted notes DB (`sqlcipher4` hook, secure-storage key, verified in-place migration from plaintext — header no longer readable, notes intact); backup JSON **saved to file** on export (copy dialog fallback) + **Import from JSON file**; Settings → **App updates** (GitHub check, auto-check on startup + auto-install checkboxes, ABI-matched download + installer) and **Phone & permissions** container (live Granted/Not granted for microphone/notifications/install/vibrate/internet, Grant requests in place, Revoke opens system settings); workspace cleanup **13.15 GB → 0.31 GB** keeping only latest universal (204.1 MB) + arm64 (91.5 MB) release APKs in gitignored `release_apk/`; 241 tests, analyze clean; emulator-verified migration + permissions grant flow (real phone disconnected mid-session). |
| 2027-01-02 | `9bf16b5` | `feat(cloud)`: Phase 5 Cloud AI Gateway — FastAPI backend in `backend/` (email-OTP auth + rotating refresh tokens, metadata-only credit ledger, free 100/mo + 1,000-credit/30-day trial, summarize 2/5/10 charged only on provider success, rate limits, OpenAI-compatible adapter + mock, Docker/Postgres shapes); PII redaction→rehydrate per request (email/phone/PAN/Aadhaar/IFSC/Luhn cards, discarded mapping); client behind `FEATURE_CLOUD_AI` (default off) **plus** `CLOUD_GATEWAY_URL`, secure-storage session, Settings → Cloud AI page (OTP/consent/usage), assistant router step 4 cloud summarizer with extractive fallback, DB schema v2 `usage_ledger`; 13 backend tests + live uvicorn smoke, 264 Dart tests, analyze clean, debug APK builds; `docs/phase5-decisions.md` + backend README; production hosting/provider key/payments pending. |
| 2027-01-02 | `057d2fc` | `docs`: record `9bf16b5` in build.md commit log; restore root `.gitignore` (deleted via GitHub web in `691da2c` — protects `release_apk/`, `.env` secrets, build caches; first restore attempt was UTF-16 via PowerShell redirection and briefly staged the local APKs — caught before push, rewritten UTF-8 and force-with-lease pushed). |
| 2027-01-02 | `PENDING_RELEASE` | `build(release)`: rebuilt from latest code (Phase 5, `9bf16b5`) — universal release **204.1 MB** + splits **arm64 91.5 MB / x86_64 90.2 MB / armeabi-v7a 23.4 MB**, all `--obfuscate --split-debug-info` and apksigner-verified to the owner cert (`DC:F8:9F:…:11:C6`); symbols zip (4 MB); all five assets `--clobber`-uploaded to the GitHub **v1.0.0** Release (debug APK asset untouched) and release notes refreshed (sizes + Phase 5 note); locally only latest universal + arm64 kept in gitignored `release_apk/`. |
