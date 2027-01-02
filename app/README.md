# Local AI Notes — Flutter app

Offline-first, privacy-first notes for Android and iOS.

**Status:** Phase 0 (foundation), Phase 1 (Local Notes MVP), Phase 2
(Local Assistant), Phase 3 (Voice MVP, behind `FEATURE_VOICE`, on by
default), Phase 4 (Smart On-Device: semantic search/FAQ matching +
optional RAM-gated on-device intent model behind `FEATURE_LOCAL_MODEL`, on
by default), and Phase 5 (opt-in Cloud AI Gateway client behind
`FEATURE_CLOUD_AI` + `CLOUD_GATEWAY_URL`, both off/unset by default; backend
in `../backend/`) are implemented. Automated tests, emulator smoke checks, and
real on-device whisper.cpp transcription pass. Spoken-audio accuracy and
intent-model inference quality/latency still need a physical device. See
[`../build.md`](../build.md) for the phase
summaries, [`../local-ai-notes-roadmap.md`](../local-ai-notes-roadmap.md)
for the roadmap, [`../docs/phase2-decisions.md`](../docs/phase2-decisions.md)
for engine/tier/license research and the clean-room policy,
[`../docs/phase3-decisions.md`](../docs/phase3-decisions.md) for the Phase 3
voice decisions, and [`../docs/phase4-decisions.md`](../docs/phase4-decisions.md)
for the Phase 4 semantic/intent-model decisions and pending verifications.

## What works now

- Local notes in SQLite (Drift) with UUIDs, autosave, tags,
  pin/archive/trash/restore, undo delete, delete forever, and empty trash.
- Full-text search (SQLite FTS5) plus view and tag filters.
- JSON backup export (copy to clipboard) and import (paste, optional replace)
  from Settings, plus confirmed "Delete all local data".
- Outbox events recorded in the same transaction as every note mutation
  (local-only; no sync worker exists yet).
- **Local Assistant** (fully offline — no network; rule parser + bundled FAQ,
  with an optional on-device intent model in Phase 4):
  - Ask common questions from the bundled 19-entry FAQ (keyword/token
    matching plus a Phase 4 semantic TF-IDF/fuzzy backstop) or say `help`.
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
- **Voice MVP** (only visible with `FEATURE_VOICE=true`; still off until you
  turn on **Voice input** in Settings or from the Voice tab):
  - Hold-to-talk dictation (pointer down/up; a tap-to-toggle fallback is also
    available) with runtime microphone permission requested on first use.
  - Audio is captured as 16 kHz mono PCM chunks **in memory only** — no
    recording files are written or uploaded. Takes up to 60 s; very short
    takes are rejected.
  - On-device transcription with whisper.cpp via
    `whisper_cpp_flutter_plus 0.5.1` (MIT); progress bar with Cancel.
  - Editable review card (suggested title + transcript); **Save note**
    stores a local note with `source: voice`, shows "Saved to Notes" with
    **Open**, and resets the form. **Discard** drops the transcript.
  - **Clean up dictation text** (Settings → *Clean up dictation text*, on
    by default): optional rule-based polish applied to the transcript
    before review — removes filler words (um/uh), fixes capitalization,
    standalone "i", spacing, and final punctuation. Turn it off for the
    raw transcript. (Basic whitespace/marker cleanup always applies.)
  - Model manager (Settings → *Models & downloads* → *On-device models*, or
    from the Voice tab): lists Tiny English (74.1 MB), Base English
    (141.1 MB), and Small Multilingual incl. Hindi (181.3 MB) with exact
    bytes, license, source (`ggerganov/whisper.cpp`, MIT), and full SHA-256.
    Models are **never bundled or auto-downloaded**. Two side-by-side ways
    to add one: **Import from storage** — pick the exact `.bin` file you
    downloaded yourself (size + SHA-256 checked, wrong files rejected) —
    or **Download from URL** — the official HTTPS link on each card, or
    paste your own HTTPS link for that model. Watch progress, cancel,
    retry after an error, or delete after confirmation. Files live in
    app-private storage (`whisper_models/`), and SHA-256 is checked on
    download/import and again before the first load.
  - The small ⓘ button (top right on the Voice page and model manager)
    explains which models work: only the three whisper.cpp `.bin` models
    above; only Small Multilingual understands Hindi (the English models
    cannot). Telegram TinyASR packs (`.tzf.gz`/`.gguf` incl. the audio.cpp
    GGUF fork, GPL-3.0 weights, own runtime) and `.safetensors`/ONNX
    models do **not** work here and are rejected — see
    `../docs/phase3-decisions.md` §9.2–9.3. The Voice page also shows a
    can/cannot line for the selected model.
  - Notes-only; no audio is retained after a take. Friendly notices cover
    no model, permission denied, short takes, silence, mic errors, failed
    transcription, and a vanished/corrupt model file.
- **Smart search (Phase 4, always on, no download):** exact FTS5/token
  matching still runs first everywhere. When it finds nothing, a local
  TF-IDF + fuzzy-token index ranks your notes (and a typo query like
  "insurence" still finds the insurance note), backs up FAQ matching
  ("How do I bakup my notes?"), and helps the assistant resolve note names
  with typos. Works offline and for Hindi/Devanagari text.
- **Optional on-device intent model (Phase 4):** Settings → *On-device
  intent model* or the robot button at the top of Assistant (only with
  `FEATURE_LOCAL_MODEL`, on by default). The Assistant sheet shows your
  detected RAM and recommends catalog models that fit it — Qwen3 0.6B Q4
  (378 MB, fastest), Qwen2.5 1.5B Instruct Q4 and Qwen3 1.7B Q4 (6 GB+
  tier) — each downloadable on tap with SHA-256 verification, plus
  **Import from storage** and **Download via URL** buttons for any other
  llama.cpp chat GGUF, and a "Which models work?" info dialog. When a
  model is installed it runs fully offline: it proposes validated
  create/search/dial/open/summarize actions (always confirmed before
  running) and summarizes notes with "AI summary … (on-device model)",
  falling back to rules/FAQ/extractive summaries on any failure. The `?`
  button at the top of Assistant opens the saved FAQ questions & answers.
  On smaller phones the sheet explains the 6 GB-class gate and smart
  search still works. Delete models any time.
- `FEATURE_VOICE` and `FEATURE_LOCAL_MODEL` default to `true` (opt out with
  `--dart-define=FEATURE_VOICE=false` / `FEATURE_LOCAL_MODEL=false`);
  `FEATURE_CLOUD_AI` remains off by default (Phase 5: additionally needs
`CLOUD_GATEWAY_URL` set to enable; signed-in consent is required before
anything is sent); `FEATURE_SYNC` remains off by default. No model
  files are bundled.
- Not yet verified: spoken-audio accuracy on a physical device (the emulator
  mic is silent) and the Dimensity 6300 / Hindi benchmark; iOS builds require
  macOS/Xcode. The x86_64 emulator exercises the model manager, download,
  checksum/delete, and save-as-note flows; transcription there needs a local
  arm-enabled plugin fork (kept out of the repo), so real devices are the
  reference for ASR.

## Quick start

```powershell
flutter pub get
flutter analyze
flutter test
flutter run
```

Build-time flags (voice and the Phase 4 local model default **on**; cloud
and sync default off):

```powershell
flutter run --dart-define=APP_ENV=dev --dart-define=FEATURE_VOICE=false --dart-define=FEATURE_LOCAL_MODEL=false
```

To try the Voice MVP UI, build with the flag on (or just the default build):

```powershell
flutter run --dart-define=FEATURE_VOICE=true
```

Then open **Voice** → **Turn on voice input** → **Choose a model** →
**Download** (needs internet for the one-time download) → hold the mic and
speak → edit the transcript → **Save note**. After a model is downloaded,
dictation itself performs no network requests (airplane mode works).

Optional assistant help line (used only by the confirmed `call help`
action; empty by default):

```powershell
flutter run --dart-define=HELP_PHONE_NUMBER="+91 98765 43210"
```

## Tests

```powershell
flutter test
```

212 tests total. Suites cover schema v1 + FTS triggers, FTS query building,
repository CRUD/search/trash/outbox/backup/persistence, widget flows (search,
filters, autosave, card actions, settings backup/import/delete, shell
navigation), the Phase 2 assistant (strict action schema, rule parser, FAQ
catalog + matcher, extractive summarizer, local assistant service, controller
confirm/cancel/undo/supersede/failure/log safety, and widget flows), the
Phase 4 smart features, and the Phase 3 voice MVP:

- `voice_model_store_test.dart` — catalog pinning and a real download against
  a local HTTP server (progress, SHA-256 verify/mismatch, resume, delete,
  corrupted-file rejection).
- `voice_models_controller_test.dart` — lazy scan, progress, cancel, delete,
  error mapping, selection/fallback, corrupted-model handling, privacy-safe
  logs.
- `voice_session_controller_test.dart` — permission/short-take/silence
  handling, in-memory PCM transcription, buffer clearing, model reuse/reload,
  60 s auto-stop, cancel during recording/transcription, errors and
  recovery, vanished/corrupt model handling, disposal, log privacy, plus
  basic-cleanup/polish transcript units and the cleanup-off path.
- `voice_flow_test.dart` — flag-off 3-tab shell + gated pages; flag-on
  4-tab shell, Settings/model-manager navigation, model metadata, download
  progress/cancel/checksum error/retry/delete confirm, full dictate → edit →
  save flow, notices, in-flight cancel, multilingual model switch, the
  side-by-side import/URL selector, import success/rejection, custom-URL
  HTTPS validation, info-button dialogs, and per-model capability lines.
- Phase 4: `text_embedding_test.dart` (TF-IDF cosine + fuzzy coverage,
  typos/joined words, Devanagari), `semantic_search_test.dart` (repository
  fallback), `local_model_store_test.dart` (real loopback-HTTP download,
  SHA-256/size verification, corrupt-file rejection, delete),
  `local_model_controller_test.dart` (RAM gate, progress, cancel cleanup,
  retry, log privacy), `local_model_intent_test.dart` (intent proposals,
  id-action rejection, failure fallback, rules/FAQ precedence, semantic
  FAQ/lookup backstops), and `local_model_settings_flow_test.dart` (gate
  message, download → installed → delete, flag-off hiding, typo search).
- Native whisper.cpp inference itself is not executed in unit/widget tests
  (fakes are used); device verification is tracked in
  `../docs/phase3-decisions.md` §6.

## Contributor notes

- Material widgets come from `package:material_ui/material_ui.dart` on this
  Flutter version (not `package:flutter/material.dart`).
- Drift codegen: `dart run build_runner build` (plain command; build_runner
  2.17 ignores `--delete-conflicting-outputs`). Do not add
  `sqlite3_flutter_libs`; Drift uses `sqlite3` native assets.
- AI/cloud/voice/sync features are behind `FeatureFlags` and must stay
  optional. `FEATURE_VOICE=true` is additionally gated by the in-memory
  **Voice input** switch (on by default); every voice route/page renders a
  gated message and the shell keeps its original 3-tab layout when the flag
  is off.
- Phase 3 added `whisper_cpp_flutter_plus 0.5.1` (MIT; pulls `http 1.7.0`
  and `ffi 2.2.0`) and `crypto 3.0.8`; the 2026-12-29 update added
  `file_picker 13.6.3` (MIT) for model-file import — see
  [`../THIRD_PARTY_NOTICES.md`](../THIRD_PARTY_NOTICES.md). Do not add
  `whisper_flutter_new` (GPL-3.0) or `whisper_ggml` (LGPL ffmpeg-kit).
- Model files are never committed, bundled, or auto-downloaded. The catalog
  in `lib/features/voice/domain/voice_model.dart` pins every URL to a
  Hugging Face commit, exact byte size, and SHA-256; keep the model manager
  UI copy (size/checksum/license/source) in sync with any catalog change.
- The plugin ships native whisper/ggml/parakeet libraries for Android
  `arm64-v8a` and `armeabi-v7a` only (no x86_64), so the x86_64 emulator
  cannot transcribe; it still exercises the model manager and download
  verification.
- Clean-room rule: features/ideas from any notes app are fine, but do not
  copy code/assets from closed-source apps or AGPL/GPL projects (Joplin,
  Standard Notes, Logseq are AGPL and off-limits for code). Keep runtime and
  model dependencies permissively licensed and attributed.
- Never log note text, titles, tags, transcripts, audio, phone numbers,
  queries, or other personal data; use `AppLogger` with whitelisted keys
  (`mode`, `status`, `phase`, `duration_ms`, etc.). Error logs store only the
  exception runtimeType.
- `android/gradle.properties` sets `kotlin.incremental=false` so debug APK
  builds do not fail on locked Kotlin incremental cache files on Windows.
- iOS builds require macOS/Xcode and are still unverified.
