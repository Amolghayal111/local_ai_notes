# Phase 3 — Voice MVP: Decisions, Models & Handoff

**Date:** 2026-12-27
**Scope:** Phase 3 of the Local AI Notes roadmap — push-to-talk dictation with
runtime permissions, on-device speech recognition, an editable transcript that
saves as a local note, and a lazy model download manager (size, checksum,
progress, delete). No embeddings, intent model, cloud AI, or sync work was
started; `FEATURE_LOCAL_MODEL`, `FEATURE_CLOUD_AI`, and `FEATURE_SYNC` remain
`false` and un-wired. `FEATURE_VOICE` remains `false` by default.

This document records the Phase 3 decisions (several need owner sign-off),
the exact model catalog, the privacy design, and what is still unverified.

---

## 1. Decisions taken (owner sign-off requested)

| # | Decision | Status / why | What the owner should confirm |
|---|---|---|---|
| 1 | **ASR runtime is whisper.cpp only for this MVP** via `whisper_cpp_flutter_plus 0.5.1` (MIT). Device `SpeechRecognizer` is not used in Phase 3. | `docs/phase2-decisions.md` suggested "device STT guarded offline first, whisper.cpp fallback". In practice Android/OEM speech services cannot be guaranteed to stay offline or avoid network/model-download behavior across ROMs, so the MVP uses one deterministic, fully local engine. Device STT can still be added later as a zero-download option. | Accept whisper.cpp-only for MVP, or ask for a device-STT path in a later phase. |
| 2 | **Model host is Hugging Face `ggerganov/whisper.cpp`, pinned to commit `5359861c739e955e79d9a303bcbc70fb988958b1`**, with exact sizes and SHA-256 values checked into code. | Download URLs are immutable-style `/resolve/<commit>/<file>` links; the downloader verifies SHA-256 before a file becomes usable, and the store re-verifies at first model load. | Confirm HF is an acceptable host for India/users (reachability, mirroring). A self-hosted/CDN mirror would only require changing catalog URLs/checksums. |
| 3 | **Three model tiers: Tiny English (default), Base English, Small Multilingual (5-bit).** | Covers fast English, better English, and Hindi/multilingual. All are MIT-tagged and small enough for mid-range phones; tiers are user-downloaded only. | Confirm the tier list/default. Optional follow-up: gate Small Multilingual to 6 GB+ devices (currently shown to everyone with "Best on 6 GB+ phones" copy). |
| 4 | **Microphone-denied UX uses guidance text only** ("Allow microphone access in your device settings, then try again"). | No extra settings-opening plugin was added; avoids another platform dependency. | Decide whether a future build should add an "Open settings" button (needs `app_settings`-style plugin or platform channel). |
| 5 | **No audio retention at all.** Recorder streams 16 kHz mono PCM into memory; buffers are cleared after transcription/cancel; nothing is written to disk or uploaded. Only model files are downloaded (on explicit tap). | Meets the roadmap exit criterion "no audio stored/sent" by construction. | Confirm this is the desired privacy default (no saved recordings feature in MVP). |
| 6 | **x86_64 emulator is not a transcription target.** The plugin ships native whisper libs only for Android `arm64-v8a` and `armeabi-v7a`. | Emulator smoke verified the gated UI, model manager, **real download/checksum/install/delete**, and graceful `modelUnavailable` handling when transcription is attempted without arm libs. | **Physical arm64 Android device needed** for end-to-end dictation + the Dimensity 6300 / 6 GB benchmark (see §6). |
| 7 | **iOS is implemented but unverified.** | `NSMicrophoneUsageDescription` added; plugin supports iOS 14+ and the app targets iOS 15.0. No macOS/Xcode is available in this environment. | Build/run on an iOS device or simulator with mic later. |

### Rejected alternatives (recorded for license/source hygiene)

| Option | Finding | Decision |
|---|---|---|
| Android `SpeechRecognizer` | Offline/no-network behavior varies by OEM and may trigger network/model downloads; not guaranteed local-only. | Not used in MVP; possible later zero-download path. |
| `whisper_flutter_new` | GPL-3.0. | **Blocked** by permissive-only policy. |
| `whisper_ggml` | Pulls LGPL-3.0 `ffmpeg-kit`-based media dependency. | **Blocked** (LGPL). |
| `sherpa_onnx` | Apache-2.0, but no single-file model/shim matching the app's simple catalog workflow; Phase 2 research also found no Hindi model. | Kept in reserve; not added. |
| `whisper_cpp_flutter_plus` | MIT; vendors whisper.cpp v1.9.2 + ggml + parakeet core (MIT); native Android build for arm64-v8a/armeabi-v7a. | **Adopted** (pinned `0.5.1`). |

---

## 2. Model catalog (lazy downloads, never bundled)

Defined in `app/lib/features/voice/domain/voice_model.dart`. Model files are
**not** in the repository or APK/IPA. The UI shows display name, tier badge,
size in bytes, language coverage, license, source, and full SHA-256.

| Id | Display name | File | Size (bytes) | Size label | Language | Badge | SHA-256 |
|---|---|---|---|---|---|---|---|
| `tiny-en` | Tiny English | `ggml-tiny.en.bin` | 77,704,715 | 74.1 MB | English only (`languageTag: en`) | Fast | `921e4cf8686fdd993dcd081a5da5b6c365bfde1162e72b08d75ac75289920b1f` |
| `base-en` | Base English | `ggml-base.en.bin` | 147,964,211 | 141.1 MB | English only (`en`) | Balanced | `a03779c86df3323075f5e796cb2ce5029f00ec8869eee3fdfb897afe36c6d002` |
| `small-multi` | Small Multilingual | `ggml-small-q5_1.bin` | 190,085,487 | 181.3 MB | Multilingual incl. Hindi (`auto`) | Multilingual | `ae85e4a935d7a567bd102fe55afc16bb595bdb618e11b2fc7591bc08120411bb` |

URL template (all three files):
`https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/<file>`

License and source recorded in the app: **MIT**, `ggerganov/whisper.cpp`.
Sizes and SHA-256 values are the Hugging Face LFS metadata for that pinned
revision (checked 2026-12-27). The files are GGML conversions of OpenAI
Whisper weights (OpenAI Whisper is MIT-licensed). `ggml-small-q5_1.bin` is a
5-bit quantized multilingual model; `languageTag: auto` lets whisper.cpp
auto-detect the language.

Re-verify sizes/checksums if the pinned revision or host changes. The
downloader verifies SHA-256 itself, and `WhisperModelStore.verifiedModelPath`
hashes again through the plugin's `WhisperModelManager.findCatalogModel`
before the first model load per session; a mismatch raises `FormatException`,
which the session handles as a damaged model (file removed, actionable
notice shown).

### Storage location

`WhisperModelManager` defaults to the app-support directory's
`whisper_models/` folder. On the Android emulator that was
`/data/user/0/com.localainotes.local_ai_notes/files/whisper_models/`.
Partial downloads are `*.part` files in the same folder and are resumed by
the plugin's downloader. No model is bundled, and nothing is downloaded until
the user taps **Download** in the model manager.

---

## 3. Runtime architecture and behavior

### 3.1 Feature gating and UI

- `FEATURE_VOICE=false` (default): the shell keeps the original 3 tabs
  (Notes / Assistant / Settings) with unchanged indices/destinations; the
  Settings `On-device models` tile keeps the disabled "Soon" state; `/voice`
  and `/settings/models` render a gated "Voice input is off in this build"
  message if reached directly.
- `FEATURE_VOICE=true`: the shell adds a **Voice** tab (order Notes / Voice /
  Assistant / Settings) and the Settings **Models & downloads** card opens
  `/settings/models`.
- A second, in-memory gate: the existing Settings **Voice input** switch is
  still off by default. The Voice tab shows a "Voice input is off" card with
  **Turn on voice input**; enabling writes only the in-memory setting. No
  speech model is ever downloaded automatically.
- Voice tab (`Voice note`, subtitle `On-device dictation`):
  - privacy banner ("Audio is transcribed on this device, then discarded.
    Nothing is recorded to a file or uploaded."),
  - model status card (none installed → **Choose a model**;
    installed → "Speech model ready" + **Manage** + choice chips when more
    than one model is installed),
  - push-to-talk control: hold the mic (`Listener` pointer down/up/cancel;
    releasing stops and transcribes), with a tap-to-toggle fallback
    ("Prefer tapping? Start recording" → "Stop & transcribe"),
  - review card (after transcription): editable **Title** (suggested from
    the first words of the transcript) and **Transcript**, **Discard** and
    **Save note**. Saving creates a note through `NotesRepository` with
    `source: NoteSource.voice`, shows "Saved to Notes" with **Open** (opens
    the note editor), and resets the review card. Saved notes appear in Notes
    and the editor like any other note.
  - Lifecycle: pausing/hiding the app cancels an active take/transcription.
- Model manager (`On-device models`, root route `/settings/models`):
  - per-model card: name, badge, description, size (label + exact bytes),
    language, `License: MIT · Source: ggerganov/whisper.cpp`, full SHA-256,
    status/action area;
  - **Download** → determinate progress bar + `"NN% · X MB of Y MB"` +
    **Cancel**; **Cancel** stops the stream and leaves partial bytes on disk
    for resume; failures show actionable text and **Retry**;
  - **Installed** → **Delete** with confirmation dialog ("Delete model?
    Delete <name> (<size>) from this device?…"); delete removes both the
    model file and any `.part` file, and asks the voice session to unload the
    active engine when that model was loaded;
  - users are told that no model is bundled, files come from Hugging Face
    over HTTPS, and SHA-256 is verified before use.

### 3.2 Dictation state machine

`VoiceSessionController` (`Notifier<VoiceSessionState>`):

- Phases: `idle → recording → transcribing → review` (plus notices).
- Guards: a model must be installed and selected; otherwise `noModel`.
  Permission is requested through `WhisperRecorder.requestPermission()`
  (`permissionDenied` if refused); failures map to `micError`.
- Capture: 16 kHz mono PCM chunks (100 ms chunks) stream from
  `WhisperRecorder.start(sampleRate: 16000, chunkMilliseconds: 100)` into an
  in-memory list of `Float32List`s. **No file is written.**
- Limits: maximum take length 60 s (auto-stop at 60 s); takes shorter than
  400 ms are rejected with `tooShort` after the mic is released.
- Transcription: the first take per selected model calls
  `store.verifiedModelPath(model)` (SHA-256 verification) then
  `WhisperEngine.load(path)`; subsequent takes reuse the loaded engine until
  the model changes, is deleted, fails, or the provider disposes (unload).
  `transcribe` runs with `language: 'en'` or `'auto'` per the model and
  `WhisperPerformanceMode.responsive`; progress 0–100 maps to the bar.
- Transcript cleanup (`cleanTranscript`): trims, strips whisper edge
  silent-audio markers such as `[BLANK_AUDIO]` / `[SILENCE]`, collapses
  whitespace. If nothing remains → `noSpeech`; otherwise enters `review`.
- Cancel: allowed while recording or transcribing. During transcription it
  bumps a generation counter and calls `VoiceTranscriber.cancel()`
  (`WhisperTask.cancel()`); late results are ignored. Buffered audio is
  cleared. Discard in review clears the transcript.
- Failure notices (`VoiceNotice`): `noModel`, `permissionDenied`, `micError`,
  `tooShort`, `noSpeech`, `transcriptionFailed`, `modelUnavailable`,
  `modelDamaged`. `noModel`/`modelDamaged` banners offer
  **Open models & downloads**.
- Vanished file: `verifiedModelPath` returns `null` → session logs
  `voice.model_missing`, rescans storage, and shows `noModel`.
  Checksum mismatch → `reportCorrupt` removes the file, clears selection,
  and shows `modelDamaged`.
- Teardown: provider disposal cancels subscriptions, clears buffers, stops an
  active recorder, and unloads the engine. Audio subscriptions are detached
  without blocking state updates on stream teardown; callbacks ignore chunks
  once a take is ending/cancelled.

### 3.3 Privacy and logging

- Audio: memory only (`Float32List` buffers); cleared in `_takeSamples()`,
  `_clearBuffer()`, cancel, error, discard, and provider disposal. The
  recorder path never writes recording files. The only network traffic is
  downloading a model file after an explicit user tap.
- Transcripts and note content: never logged. Log calls use `AppLogger` with
  whitelisted metadata only (`feature`, `mode` = catalog model id or
  assistant-like fixed values, `status`, `phase`, `duration_ms`); error logs
  store only the exception runtimeType.
- Voice events:
  - `voice.permission` (`status: granted|denied`)
  - `voice.record` (`phase: started|stopped|cancelled`; `status: ok|too_short`)
  - `voice.transcribe` (`status: ok|empty`, `duration_ms`)
  - `voice.model_download` (`phase: started|cancelled|completed`,
    `duration_ms` on completion)
  - `voice.model_select` (`status: ok`)
  - `voice.model_delete` (`phase: completed`)
  - `voice.model_corrupt` (`status: removed`)
  - `voice.model_missing` (warning; `mode: <model id>`)
  - `voice.note_saved` (`status: ok`)
  - Failures: `voice.permission_failed`, `voice.record_failed`,
    `voice.model_load_failed`, `voice.transcribe_failed`,
    `voice.model_download_failed` (`status: checksum|network|storage|unknown`),
    `voice.model_delete_failed`, `voice.model_corrupt_delete_failed`,
    `voice.models_scan_failed`, `voice.note_save_failed`.
- No audio, transcript text, note title/body/tags, word counts, or user
  queries are logged.

### 3.4 Permissions and platform config

- Android (`app/android/app/src/main/AndroidManifest.xml`):
  `RECORD_AUDIO`, `INTERNET`, and
  `<uses-feature android:name="android.hardware.microphone" android:required="false" />`.
  No storage permission is needed (app-private storage). The plugin manifest
  also declares `RECORD_AUDIO`.
- iOS (`app/ios/Runner/Info.plist`): `NSMicrophoneUsageDescription`.
- Permissions are requested at the moment of the first take, not at launch.
  Denied permission shows manual-settings guidance (see decision #4).

---

## 4. Model manager internals

- `VoiceModelStore` (interface) + `WhisperModelStore` (plugin-backed):
  - `installedModelIds`: lists `.bin` files in the model directory and
    compares exact file length (fast scan only; real SHA-256 is enforced on
    download and at first load).
  - `download`: wraps `WhisperModelManager.download` (resumable, HTTPS-only,
    checksum-verified `.part` → final rename) and maps bytes progress.
  - `delete`: removes `<file>` and `<file>.part` if present; missing files are
    a no-op.
  - `verifiedModelPath`: `findCatalogModel` descriptor lookup with expected
    SHA-256; returns `null` when absent, throws `FormatException` on mismatch.
  - `dispose`: closes the manager (HTTP resources).
- `VoiceModelsController` (`Notifier<VoiceModelsState>`):
  - refreshes the installed scan on build (microtask) and never downloads
    automatically;
  - entries: `checking`, `notDownloaded`, `downloading`, `deleting`,
    `installed`, `failed`; percent/bytes progress; error kinds `network`
    (`SocketException`, `HttpException`, `TimeoutException`,
    `HandshakeException`), `checksum` (`FormatException`), `storage`
    (`FileSystemException`), `unknown`;
  - only one download per model; busy entries survive refresh; failed entries
    keep their error until retried;
  - cancel bumps the generation, removes the subscription, resets status to
    `notDownloaded` (partial stays on disk for resume), and logs
    `phase: cancelled`; late progress is ignored;
  - deleting a downloading model cancels first; delete failure leaves an
    installed entry visible with a storage error;
  - selection: `selectModel` only selects installed models; when the selected
    model is removed, selection falls back to the first installed model in
    catalog order (or none); a completed download becomes selected if nothing
    installed was selected.
  - `reportCorrupt` deletes a failed-checksum file and clears selection.

---

## 5. Dependencies added in Phase 3

| Addition | Version | License | Purpose / notes |
|---|---|---|---|
| `whisper_cpp_flutter_plus` | `0.5.1` (pinned) | MIT (Copyright (c) 2026 Gurwinder Singh) | Native whisper.cpp bindings, PCM recorder stream, resumable checksum-verifying downloader, model manager. Vendors whisper.cpp v1.9.2, ggml, and parakeet core under MIT (Copyright (c) 2023–2026 The ggml authors). |
| `http` | `1.7.0` (transitive) | BSD-3-Clause (Dart project authors) | Pulled by the plugin for HTTP downloads. |
| `ffi` | `2.2.0` (transitive) | BSD-3-Clause (Dart project authors) | Pulled by the plugin for native bindings. |
| `crypto` | `3.0.8` (dev dependency in this app; also a plugin dependency) | BSD-3-Clause (Dart project authors) | Used by `voice_model_store_test.dart` to compute SHA-256 of test payloads. |

Native libraries packaged in the debug APK (arm64-v8a and armeabi-v7a only):
`libwhisper.so`, `libwhisper_flutter.so`, `libggml.so`, `libggml-base.so`,
`libggml-cpu.so`, `libparakeet.so` (plugin-internal core; not referenced by
this app's Dart code). No model file is packaged.

No GPL/AGPL/LGPL code, no CC-NC models, and no model binaries were added.
See `../THIRD_PARTY_NOTICES.md` for attribution.

---

## 6. Verification status and what is still needed

### Verified in this environment

- **Automated:** `dart format lib test` clean, `flutter analyze` clean, and
  **159 tests pass** (114 prior + 45 new Phase 3 tests):
  - `test/features/voice/voice_model_store_test.dart` — catalog pinning
    (HTTPS, pinned revision, SHA-256 format), real download with local HTTP
    server, progress, SHA-256 verification, mismatch rejection (no leftover
    file/partial), resume from `.part`, delete (model + `.part`, missing is
    safe), size-based scan, corrupted equal-size file rejection.
  - `test/features/voice/voice_models_controller_test.dart` — lazy scan/no
    auto-download, progress/completion/selection, checksum failure + retry,
    network/storage/unknown error mapping, cancel + resume, delete during
    download, delete failure, select-only-installed/fallback,
    `reportCorrupt`, failed scan recovery, log metadata/privacy.
  - `test/features/voice/voice_session_controller_test.dart` — transcript
    cleanup, no-model/permission-denied/mic errors/short takes/silence,
    in-memory transcription + clean transcript, buffer clearing and model
    reuse/reload, 60 s auto-stop, cancel during recording/transcription (+
    late result ignored), load/transcribe errors + retry, vanished model,
    corrupt model removal + re-download, recorder errors/stream end,
    unload-on-model-removed, disposal, privacy-safe logs.
  - `test/features/voice/voice_flow_test.dart` — flag-off 3-tab shell +
    disabled Settings tile + gated pages; flag-on 4-tab shell, Settings →
    model manager navigation, model details (size/language/license/source/
    SHA-256), nothing auto-downloads; download progress/cancel/checksum
    error/retry/installed/delete confirm; full dictate → edit → save flow
    (saved note has `NoteSource.voice`, SnackBar "Saved to Notes", Open goes
    to editor, note appears in Notes); denied permission / too-short /
    silence notices; vanished model notice → model manager; in-flight
    transcription cancel + late result ignored; multilingual model switch
    (`auto`); gated page messages.
- **APK build:** `flutter build apk --debug` succeeds with the new manifest;
  `--dart-define=FEATURE_VOICE=true` build also succeeds; arm-only whisper
  libs present under `lib/arm64-v8a/` and `lib/armeabi-v7a/`; manifest has
  `INTERNET` and `RECORD_AUDIO`.
- **Emulator smoke (`Medium_Phone`, Android 16K x86_64, `FEATURE_VOICE=true`
  build):**
  - 4-tab shell with Voice tab; Notes data from Phase 2 still listed;
  - Voice tab shows enable card while Voice input is off; enabling shows
    "No speech model yet"; Settings tile and "Choose a model" open the model
    manager; all three model cards render metadata;
  - real **Tiny English download** from Hugging Face completed in ~70 s:
    progress UI advanced, `files/whisper_models/ggml-tiny.en.bin.part` grew
    and was replaced by `ggml-tiny.en.bin` of exactly **77,704,715 bytes**
    (checksum verified by the plugin), status → **Installed**;
  - Voice page showed "Speech model ready · Tiny English · 74.1 MB ·
    English only";
  - dictation attempt on x86_64: recording UI worked with `RECORD_AUDIO`
    granted via adb; after Stop, "Transcribing on this device… / Starting
    the speech model…" appeared, then failed gracefully with "Couldn't start
    the speech model on this device…" (no crash; expected because the
    plugin ships no x86_64 whisper libs);
  - **Delete** with confirmation removed the file (directory empty), status
    returned to Not downloaded, and the Voice page returned to "No speech
    model yet";
  - `adb logcat` showed no `E/flutter`, `FATAL EXCEPTION`,
    `Unhandled Exception`, or `UnsatisfiedLinkError` entries.
- **Screenshots in `AI_Notes1/artifacts/`:** `phase3_home.png`,
  `phase3_voice_off.png`, `phase3_models.png`,
  `phase3_models_downloading.png`, `phase3_models_installed.png`,
  `phase3_voice_ready.png`, `phase3_recording.png`,
  `phase3_transcribing_emu.png`.

### NOT yet verified — requires owner/hardware

- **End-to-end speech recognition on a real arm64 Android device** (microphone
  permission flow, real speech → transcript, edit → save with
  `source: voice`, airplane-mode offline run, confirmation that no audio
  files are created). The x86_64 emulator cannot load the plugin's arm-only
  native libraries.
- **Three-point device benchmark** (roadmap/per Phase 2 gate) on a physical
  Dimensity 6300 / 6 GB (or equivalent) phone with real voice notes and Hindi
  samples:
  1. model load time, per-take latency/RTF, peak memory, and crash/OOM
     behavior for `tiny-en`, `base-en`, and `small-multi`;
  2. English transcription quality on normal note dictation;
  3. Hindi word error rate with `small-multi` (auto language), plus whether
     the default should stay Tiny English or switch per device RAM.
- **iOS build/run** (no macOS/Xcode here): plugin iOS build, microphone
  permission prompt text, and model download/transcription on an iOS device.
- **Model re-verification:** if Hugging Face metadata/revision or the plugin
  version changes, re-check sizes, SHA-256 values, licenses, and the notice
  text in the model manager.

---

## 7. What is intentionally NOT in Phase 3

- No device `SpeechRecognizer` fallback, no streaming/partial transcription
  results, no always-listening, no wake word, no TTS/barge-in.
- No saved audio recordings, playback, or audio export; audio is memory-only.
- No embeddings/semantic search, on-device LLM/intent model, cloud AI, or
  sync/outbox worker (Phases 4–6). `FEATURE_LOCAL_MODEL`, `FEATURE_CLOUD_AI`,
  `FEATURE_SYNC` remain off and unwired.
- No model auto-download, no bundled model files, no fine-tuning/custom
  models, no background download service.
- No settings deep-link plugin; permission denial is guidance-only.
- `voiceEnabled` remains in-memory only (resets to off on app restart), like
  Phase 0–2 settings; persistence is out of scope for this phase.

---

## 8. File map (under `app/`)

| File | Purpose |
|---|---|
| `lib/features/voice/domain/voice_model.dart` | `VoiceModelSpec`, `VoiceModelCatalog` (3 pinned models), `formatByteSize`. |
| `lib/features/voice/domain/voice_recorder.dart` | `VoiceAudioChunk`, `VoiceRecorder` interface. |
| `lib/features/voice/domain/voice_transcriber.dart` | `VoiceTranscriber` interface (`loadModel`, `transcribe`, `cancel`, `unload`). |
| `lib/features/voice/data/plugin_voice_recorder.dart` | `PluginVoiceRecorder` over `WhisperRecorder` (16 kHz, 100 ms chunks). |
| `lib/features/voice/data/whisper_cpp_transcriber.dart` | `WhisperCppTranscriber` over `WhisperEngine`/`WhisperTask` (responsive mode, progress, cancel). |
| `lib/features/voice/data/voice_model_store.dart` | `VoiceDownloadProgress`, `VoiceModelStore`, `WhisperModelStore` (download, verify, delete, `.part` handling). |
| `lib/features/voice/application/voice_models_state.dart` | Model manager state, entries, error kinds, percent/fraction. |
| `lib/features/voice/application/voice_models_controller.dart` | Lazy scan, download/cancel/delete/select/corrupt handling, privacy-safe logs. |
| `lib/features/voice/application/voice_session_state.dart` | Phases, notices, duration/progress, transcript revision. |
| `lib/features/voice/application/voice_session_controller.dart` | Push-to-talk state machine, in-memory PCM, transcription, cancel, cleanup/notices. |
| `lib/features/voice/application/voice_providers.dart` | Riverpod providers for store, recorder, transcriber, controllers. |
| `lib/features/voice/presentation/voice_page.dart` | Voice tab UI: enable card, model card, hold-to-talk, notices, review editor, save as note. |
| `lib/features/voice/presentation/voice_models_page.dart` | `/settings/models` UI: metadata, progress, retry, delete confirmation, flag gate. |
| `lib/core/router/app_routes.dart`, `app_router.dart` | `/voice` branch + `/settings/models` root route. |
| `lib/features/shell/presentation/app_shell.dart` | Flag-aware 3/4-tab bottom navigation with index remapping. |
| `lib/features/settings/presentation/settings_page.dart` | Gated "On-device models" entry (`on_device_models_tile`). |
| `android/app/src/main/AndroidManifest.xml` | `RECORD_AUDIO`, `INTERNET`, optional microphone feature. |
| `ios/Runner/Info.plist` | `NSMicrophoneUsageDescription`. |
| `test/helpers/voice_fakes.dart` | `FakeVoiceModelStore`, `FakeVoiceRecorder`, `FakeVoiceTranscriber`. |
| `test/helpers/test_app.dart` | Voice overrides in `pumpTestApp`; optional logger sink in harness. |
| `test/features/voice/voice_model_store_test.dart` | Real local-HTTP download/checksum/resume/delete tests. |
| `test/features/voice/voice_models_controller_test.dart` | Model manager controller tests. |
| `test/features/voice/voice_session_controller_test.dart` | Dictation controller + cleanup + log privacy tests. |
| `test/features/voice/voice_flow_test.dart` | Widget flows for gating, models UI, dictate/edit/save, notices, cancel. |

Related docs: `../build.md` (Phase 3 log & verification),
`../THIRD_PARTY_NOTICES.md`, `README.md`, `../local-ai-notes-roadmap.md`.

---

## 9. Addendum 2026-12-29 — model import/URL, info guidance, TinyASR evaluated and rejected

### 9.1 Implemented: two ways to add a model, side by side

The model manager (`/settings/models`) now opens with two selectable
options side by side — **Import from storage** and **Download from URL** —
for every catalog model:

- **Import from storage:** the system file picker (`.bin` only, via
  `file_picker` 13.6.3, MIT) returns a local path; `WhisperModelStore.
  importModel` copies it into `whisper_models/` (through a `.import`
  staging file), then verifies exact size **and** SHA-256 against the
  picked catalog model. A mismatch deletes the staging copy and fails with
  `VoiceModelError.importMismatch` ("Pick the exact file shown above…
  TinyASR (.tzf.gz), .safetensors and ONNX files will not work in this
  app"). The picked path is never logged.
- **Download from URL:** the existing official pinned-URL download per
  model, plus a "Download from your own URL" card: choose which catalog
  model the link is for, paste an `https://` URL (plain HTTP is refused in
  the UI), and the same size/SHA-256 verification applies — a link to a
  different file fails the checksum.
- **Info guidance:** a small ⓘ button at the top-right of both the Voice
  page and the model manager opens the same compact dialog ("Which
  models work?"): the three whisper.cpp models that work, the Hindi rule
  (only Small Multilingual understands Hindi), and what is rejected
  (TinyASR, `.safetensors`/`.pt`/`.onnx`, mismatched `.bin`). The Voice
  page model card also shows a per-model can/cannot line
  (`VoiceModelSpec.capabilityLabel`), and each model card repeats it.

Verified: `flutter analyze` clean, **171 tests pass** (12 new: store
import accept/reject against real files, controller import + custom-URL
forwarding + log privacy, widget flows for the side-by-side selector,
import success/rejection, custom-URL validation, info buttons/dialog,
per-model capability lines), debug APK builds.

### 9.2 TinyASR (`TelegramMessenger/TinyASR`) — compared, NOT adopted

Checked against the Hugging Face API/model card on 2026-12-29
(revision `fd84d0d9d53869464859e521b7e783ddae89f056`):

| Family | Pack / file | Size (bytes) | Published accuracy (model card) |
|---|---|---:|---|
| English | `models/en-es-it-pt.tzf.gz` | 32,201,841 | English FLEURS WER 7.8, Common Voice 17 WER 13.5 |
| Hindi (+Marathi, Urdu) | `models/hi-mr-ur.tzf.gz` | 31,845,582 | Hindi FLEURS 10.4 / CV17 10.8; Marathi 18.2 / 18.1; Urdu 13.1 / 13.3 |
| "Multilingual" | No single pack: 38 regional packs + `tinylid.bin.gz` (3,877,996 B, language ID only, **not** transcription) + `silero_vad.onnx.gz` (1,936,861 B) + `tinypar.tpar.gz` (714,826 B) | ~30–38 MiB per pack | vs MLKit/Apple Speech benchmarks (not vs Whisper) |

Versus the shipped Whisper catalog (`tiny-en` 77,704,715 B English-only,
`base-en` 147,964,211 B English-only, `small-multi` 190,085,487 B
multilingual incl. Hindi `auto`): TinyASR is ~3–6× smaller, and its
published Hindi/English scores are strong. **It still cannot be used in
this app**, for two independent reasons:

1. **License:** TinyASR is **GPL-3.0-or-later** (plus an app-store
   exception). This project's policy (`docs/phase2-decisions.md` §3.2)
   allows only permissive MIT/BSD/Apache components; GPL is blocked —
   the same reason `whisper_flutter_new` was rejected.
2. **Format/runtime:** runtime packs are proprietary `.tzf.gz` INT4
   Zipformer/Zapformer files for the Rust/C library at
   `github.com/dkaraush/tinyasr` — not whisper.cpp GGML `.bin`, not
   single-file ONNX, and there is no Flutter plugin. Using them would
   mean writing a new native Rust FFI runtime (plus decompression and
   per-pack tokenizers) behind `VoiceTranscriber`.

**Decision:** keep whisper.cpp (`tiny-en` default, `base-en`,
`small-multi` for Hindi/multilingual). Revisit TinyASR only if (a) the
owner changes the permissive-only license policy and open-sources the
app accordingly, and (b) a Rust FFI integration is built and benchmarked
against `small-multi` Hindi WER on the target Dimensity 6300 / 6 GB
device from §6. The in-app info dialog states this rejection plainly so
users do not import TinyASR files expecting them to work.

### 9.3 `amx-community/TinyASR-GGUF` — also cannot be used (2026-12-29)

The owner asked whether the community GGUF fork changes the verdict.
Checked on Hugging Face 2026-12-29 (revision
`56a6230b4e486b5cd00caff028644a8051bc3992`, tags `audio.cpp`, `gguf`,
`zipformer`, `license:gpl-3.0`):

- **What it is:** GGUF conversions (`architecture: audiocpp`, family
  `tinyasr`) of 12 of the 38 TinyASR Zipformer packs, for the
  **audio.cpp** runtime (Apache-2.0; support landed on its `main`
  branch 2026-12-26 — no release yet, build from source). The other
  26 packs use a different encoder (Zapformer) and are unsupported.
- **English:** `tinyasr-en-es-it-pt-q4_0.gguf` (English/Spanish/
  Italian/Portuguese; other English packs: `en-fa`, `en-km`,
  `en-ru-uk`). **Hindi:** `tinyasr-hi-mr-ur-q4_0.gguf` (Hindi/Marathi/
  Urdu). **Multilingual:** no single all-language file — each pack
  covers 1–4 languages and the language must be passed explicitly,
  so Hindi+English together would need both packs installed.
- **Why it still cannot run here:** (1) the GGUF weights are explicitly
  **GPL-3.0** ("The weights are under GPL-3.0 … and so are these GGUF
  files"), blocked by the permissive-only policy; (2) `.gguf` is only
  the container — the tensors are Zipformer transducer weights for
  audio.cpp, not Whisper-architecture weights, so whisper.cpp (our
  `WhisperEngine`) cannot load them no matter the extension;
  (3) audio.cpp has no Flutter/Android binding and no stable release,
  so using it would mean porting a C++ runtime via FFI in addition to
  the license change. The conversion changes nothing about the
  upstream model, so the §9.2 revisit conditions apply unchanged.

### 9.4 Emulator verification of §9.1–9.3 (2026-12-29)

`Medium_Phone` (x86_64) emulator, debug APK (`install -r`, existing
data preserved), driven over adb with screenshots (see `build.md`
post-Phase-3 update for the artifact list):

- Voice tab: model card shows the persisted/re-imported Tiny English
  plus the can/cannot line; top-right info button on Voice **and** on
  the Models page opens the dialog (`.gguf` wording included).
- Models page: side-by-side Import/URL selector switches both ways;
  URL mode shows official Download buttons + the custom-URL card;
  Import mode shows Import buttons and the rejection hint.
- **Real import:** deleted Tiny English in-app, picked the exact
  catalogue file from Downloads via the system picker → Installed at
  exactly 77,704,715 bytes (SHA-256 verified on device). **Wrong file**
  (Tiny file for Base English) → mismatch message, nothing installed,
  no staging leftovers. **Custom URL:** an `http://` link is refused
  in the UI ("Paste a full HTTPS link") before any network use.
- Recording via tap-toggle worked; stopping produced the expected
  graceful `modelUnavailable` notice on x86_64 (arm-only plugin libs),
  app alive, no audio files anywhere in app data, logcat clean.
- **Picker cache finding:** the picker leaves a copy of every picked
  file under `cache/file_picker/<uuid>/`. Import now deletes that copy
  after each attempt (never files outside the app cache). The first
  version failed silently because the plugin reports
  `/data/data/<pkg>/cache/...` while path_provider reports
  `/data/user/0/<pkg>/cache/...`; `_normalizeAndroidDataRoot` unifies
  the alias, and a repeat on-device import confirmed the copy is gone
  while the user's Downloads original is untouched. Still unverified
  (unchanged): real-speech accuracy, airplane-mode end-to-end, the
  Dimensity/Hindi benchmark, and iOS — all need physical hardware.

## 10. Phravia-style strategy: multi-engine catalog + optional cleanup (2026-12-29)

**Reference app:** Phravia — Voice Dictation (`com.omkar.voiceflow`,
Omkar Vahile, closed-source Play Store app; listing checked via its
APKPure mirror 2026-12-29, v1.7.1). Its published strategy: an offline
model catalog spanning Whisper, IndicConformer, Moonshine, Parakeet
and Sherpa-ONNX families, optional local text cleanup/punctuation,
auto language detection across 91 languages, plus BYO-cloud keys,
keyboard/accessibility insertion, and Wear OS dictation.

**Clean-room position:** Phravia is closed-source, so per
`docs/phase2-decisions.md` §3.2 we adopt **ideas/strategy only** — no
code, assets, copy, or UI replication. That is compatible with using
the same underlying open engines/models under their own licenses.

### 10.1 Implemented now: optional cleanup + punctuation

- New in-memory Settings toggle **Clean up dictation text**
  (`voiceCleanupEnabled`, default on, key `voice_cleanup_switch`;
  change logged as `settings.voice_cleanup_changed` with mode only).
- The always-on basic stage (`cleanTranscript`: trim, drop whisper
  edge markers, collapse whitespace) is unchanged. When the toggle is
  on, `VoiceSessionController.polishTranscript` additionally: removes
  standalone filler words (um/uh/umm/uhh/uhm/erm), capitalizes
  standalone "i", removes spaces before punctuation, capitalizes
  sentence starts, and appends a final period when text ends on a
  letter/digit (Devanagari and other scripts are only affected by the
  final period). Rule-based, offline, no model download.
- Verified: unit tests for polish + cleanup-off path, widget test for
  the toggle, and an emulator check (toggle renders under Voice input,
  switches off/on; screenshot `artifacts/phase3_cleanup_toggle.png`).

### 10.2 Multi-engine families — evaluated, integration gated

| Family | Runtime / format | License (checked 2026-12-29) | Hindi? | Notes for this app |
|---|---|---|---|---|
| Whisper | whisper.cpp GGML (current) | MIT | Only via `small-multi` | Shipped; single-file catalog works today. |
| Sherpa-ONNX | `sherpa_onnx` 2.0.4 pub package, ONNX Runtime; Android arm64/arm32/x86/x86_64 + iOS; also has a punctuation API | Apache-2.0 | Depends on model | Candidate runtime for the families below; **not linked yet** (see gate). |
| Moonshine | sherpa-onnx int8 ONNX bundles (encode/decode/preprocess + tokens) | MIT upstream (Useful Sensors); sherpa exports carry a LICENSE file | **No** — tiny/base English (newer exports add ar/es/ja/zh) | Small/fast English option; multi-file bundle. |
| Parakeet TDT 0.6B | sherpa-onnx int8 ONNX | CC-BY-4.0 (`nvidia/parakeet-tdt-0.6b-v2/v3`) | **No** — v2 English-only, v3 = 25 European languages | 0.6B params is heavy for the 4–6 GB tier; needs benchmark. |
| IndicConformer | NeMo (AI4Bharat, per-language, MIT) / ONNX exports | MIT originals; community sherpa CTC int8 exports tagged Apache-2.0 | **Yes** — per-language Hindi models exist | Most promising Hindi adder, but the sherpa ONNX exports are unverified third-party conversions (CTC, no punctuation/case in raw output — the §10.1 polish stage matters here); needs own Hindi WER check before pinning any bundle. AI4Bharat's 600M multilingual ONNX is likely too heavy for the baseline tier. |

**Gate before linking sherpa-onnx:** (1) generalize the catalog/store
from single `.bin` files to multi-file ONNX bundles (per-file
size/SHA-256, import-from-storage for bundles, engine badges in the
model manager + info dialog); (2) add a `SherpaTranscriber` behind the
existing `VoiceTranscriber` interface (no UI/controller changes
expected); (3) check APK size/native-lib impact per ABI; (4) run the
§6 Dimensity 6300 / 6 GB benchmark including Hindi WER (IndicConformer
vs `small-multi`) and memory/latency for Parakeet before offering
those tiers. Until then the shipped catalog stays Whisper-only.

### 10.3 Explicitly not adopted from Phravia

- **Keyboard / accessibility-service text insertion and Wear OS** —
  Phravia is an insert-anywhere dictation keyboard; this app is
  notes-first (dictate → review → save as note). Different product
  surface, separate store-policy review; out of roadmap scope.
- **Bring-your-own API keys / direct cloud providers** — the roadmap
  locks cloud AI behind our own gateway (Phase 5, opt-in, redacted),
  never direct provider calls from the app.
- **"91 languages" parity claim** — only languages verified for a
  pinned catalog model may be claimed in-app.
