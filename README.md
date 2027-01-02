# Local AI Notes

**Offline-first, privacy-first notes with on-device voice dictation and AI — no account, no ads, no tracking.** Your notes, audio, and transcripts never leave your phone unless you explicitly export them.

Built with Flutter (Android + iOS) for low-end phones (4–6 GB RAM class). Manual notes always work first-class; every AI feature is optional, on-device, and confirmed by you before it acts.

## Screenshots

| Notes & search | Assistant + saved FAQ | On-device AI summary |
|---|---|---|
| ![Notes home](artifacts/phone_home.png) | ![FAQ dialog](artifacts/phone_faq_answer.png) | ![AI summary](artifacts/phone_ai_summary.png) |

| Speech models | Chat model (primary: Notesmith) | Settings: models + developer |
|---|---|---|
| ![Speech models](artifacts/phase3_models_installed.png) | ![Chat model page](artifacts/phone_chat_model_page.png) | ![Settings](artifacts/phone_settings_models.png) |

## Features

### Notes (always offline)
- Create/edit notes with autosave, tags, pin/archive/trash/restore, undo delete, permanent delete
- SQLite (Drift) with FTS5 full-text search + a local semantic fallback (typos, joined words, Hindi/Devanagari still find the right note)
- JSON backup export/import via clipboard; confirmed “Delete all local data”

### Voice notes (on-device whisper.cpp)
- Hold-to-talk dictation → editable transcript → save as a note
- Audio is captured **in memory only** — never written to a file or uploaded
- Optional rule-based cleanup (filler words, capitalization, punctuation), on by default
- Models are **downloaded on demand, never bundled**: Tiny English (74 MB), Base English (141 MB), Small Multilingual incl. Hindi (181 MB) — SHA-256 verified, with import-from-storage and download-by-URL options

### Assistant (rules + FAQ + optional on-device LLM)
- Deterministic offline rules: create/append/rename/delete notes, search, summarize, open screens, dial — every mutation is shown and confirmed first
- Bundled 19-entry FAQ (the `?` button at the top of Assistant) — keyword + semantic matching, typed-question answers work offline
- Optional **chat model** (robot button in Assistant, or Settings → Chat model): RAM-tiered recommendations — **Notesmith Lite 1.7B Q4 is the primary model** (fine-tuned for structured notes: summaries, decisions, action items), plus Qwen3 0.6B (fastest), Qwen2.5 1.5B Instruct, and Qwen3 1.7B. Download on tap with checksum verification, or bring your own GGUF via **Import from storage** / **Download via URL**. 6 GB-class phones only (5 GB+ detected); smaller phones keep smart search + rules/FAQ.
- With a chat model installed, the assistant can also propose actions for phrasings the rules miss and produce AI summaries of your notes — all offline, all confirmed before anything runs

### Privacy by design
- No login, no ads, no analytics with content, no cloud required (opt-in cloud AI gateway exists behind a build flag + configured gateway URL; sync is a later phase, still off)
- Privacy-safe logging: no note text, titles, transcripts, prompts, or model output in logs — ever
- Small haptic tick on tab taps; a gentle vibration + notification “ting” when a model finishes (respecting silent/vibrate/normal ringer mode)

## Tech stack

| Layer | Choice |
|---|---|
| App | Flutter 3.50 / Dart 3.14, Material 3, Riverpod, go_router |
| Local DB | Drift + SQLite (FTS5), UUIDs, transactional outbox |
| Speech | whisper.cpp via `whisper_cpp_flutter_plus` (MIT) |
| Chat LLM | llama.cpp via `llamadart` (MIT), GGUF models downloaded on demand |
| Search | FTS5 + local TF-IDF/fuzzy semantic index |
| Tests | 233 unit/widget tests (`flutter test`) |

See [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md) for dependency/model licenses and pinned checksums, [`docs/`](docs/) for per-phase decision records, [`local-ai-notes-roadmap.md`](local-ai-notes-roadmap.md) for the phased plan (including researched candidate models), and [`build.md`](build.md) for the full build/verification log.

## Build & run

```powershell
cd app
flutter pub get
flutter analyze
flutter test
flutter run
```

Useful build flags (voice and the on-device chat features are **on by default**):

```powershell
# Turn the on-device models off for a build
flutter run --dart-define=FEATURE_VOICE=false --dart-define=FEATURE_LOCAL_MODEL=false

# Optional help-line number for the assistant's confirmed "call help" action
flutter run --dart-define=HELP_PHONE_NUMBER="+91 98765 43210"
```

### Release signing

Release builds are signed with the developer's personal key.
`android/key.properties` + `android/app/upload-keystore.jks` live only on
the developer's machine (gitignored — back them up somewhere safe; losing
them means future updates cannot reuse this signing identity).
Certificate SHA-256:
`DC:F8:9F:5D:48:7B:89:BB:D3:A0:42:AD:0F:E5:19:17:8E:6F:D2:32:FB:FE:7D:39:08:80:6D:8A:6D:91:11:C6`

```powershell
flutter build apk --release   # signed when key.properties exists; debug-signed otherwise
```

The GitHub v1.0.0 release carries both `local-ai-notes-v1.0.0-release.apk`
(personal-key signed) and `local-ai-notes-v1.0.0-debug.apk` — Android
cannot install one over the other without uninstalling first.

## Project status

- **Phase 0–2** — Foundation, offline notes MVP, local assistant: complete
- **Phase 3** — Voice MVP (whisper.cpp dictation + model manager): implemented, real-device verified
- **Phase 4** — Smart on-device (semantic search, RAM-gated chat models incl. Notesmith primary, model summaries): implemented, verified on a real phone
- **Phase 5/6** (cloud AI gateway, sync): Phase 5 implemented (opt-in gateway in `backend/`, flag + gateway URL off by default; production hosting pending); Phase 6 sync planned, not started

## Developer

Developed by [@Amolghayal111](https://github.com/Amolghayal111) — see the Developer card in Settings → *Help · Contact developer*.

Licenses for third-party packages and downloaded models are listed in [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md). No model weights are bundled in this repository or the APK.
