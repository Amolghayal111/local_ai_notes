# Third-Party Notices

Local AI Notes is built with Flutter and the open-source packages listed
below. All packages are used under their respective permissive licenses. The
full license text for each package is available in the package source
(pub.dev or the package's repository).

**Phase 3 status:** no speech model file is bundled or downloaded in this
repository or in the built app. With `FEATURE_VOICE=true`, the user can
explicitly download a MIT-licensed whisper.cpp model from Hugging Face into
app storage after the app has been installed. The MIT-licensed
`whisper_cpp_flutter_plus` plugin ships the whisper.cpp v1.9.2, ggml, and
parakeet native libraries for Android arm64-v8a / armeabi-v7a (and iOS).
Runtime and model choices are documented in `docs/phase2-decisions.md` and
`docs/phase3-decisions.md`.

Last updated: 2027-01-02 (Phase 5).

**Phase 4 status:** the optional intent model is likewise not bundled. On
6 GB-class devices (RAM gate) the user can explicitly download the
Apache-2.0 `Qwen3-0.6B-Q4_K_M.gguf` from Hugging Face into app storage;
`llamadart` (MIT) provides the llama.cpp runtime. See the downloaded-model
table below and `docs/phase4-decisions.md`.

---

## Direct runtime dependencies

| Package | Version | License | Copyright / project |
|---|---|---|---|
| Flutter SDK | 3.50.3 | BSD-3-Clause | Copyright 2014 The Flutter Authors |
| `material_ui` | 1.14.0 | BSD-3-Clause | Copyright 2013 The Flutter Authors |
| `cupertino_icons` | 1.0.9 | MIT | Copyright (c) 2016 Vladimir Kharlampidi |
| `flutter_riverpod` | 3.5.0 | MIT | Copyright (c) 2020 Remi Rousselet |
| `go_router` | 18.2.1 | BSD-3-Clause | Copyright 2013 The Flutter Authors |
| `drift` | 2.36.0 | MIT | Copyright (c) 2021 Simon Binder |
| `sqlite3` (Dart bindings, native assets) | 3.9.4 | MIT | Copyright (c) 2020 Simon Binder; SQLite itself is in the public domain |
| `path_provider` | 2.1.7 | BSD-3-Clause | Copyright 2013 The Flutter Authors |
| `path` | 1.9.1 | BSD-3-Clause | Copyright 2014, the Dart project authors |
| `flutter_secure_storage` | 11.2.0 | BSD-3-Clause | Copyright 2017 German Saprykin |
| `uuid` | 4.7.0 | MIT | Copyright (c) 2021 Yulian Kuncheff |
| `url_launcher` (+ Android/iOS/platform packages) | 6.3.3 (platform packages as resolved in `app/pubspec.lock`) | BSD-3-Clause | Copyright 2013 The Flutter Authors |
| `whisper_cpp_flutter_plus` | 0.5.1 (pub.dev, hosted) | MIT | Copyright (c) 2026 Gurwinder Singh. Vendors whisper.cpp v1.9.2, ggml, and parakeet core (MIT, Copyright (c) 2023–2026 The ggml authors); native bridges and model manager/recorder bindings. |
| `file_picker` | 13.6.3 | MIT | Copyright (c) 2018 Miguel Ruivo. Opens the system file picker to import a whisper.cpp `.bin` model file from device storage (2026-12-29 update); the picked file is copied into app storage and SHA-256-verified before use. |
| `http` (transitive, via `whisper_cpp_flutter_plus`) | 1.7.0 | BSD-3-Clause | Copyright 2014, the Dart project authors |
| `ffi` (transitive, via `whisper_cpp_flutter_plus`) | 2.2.0 | BSD-3-Clause | Copyright 2019, the Dart project authors |
| `crypto` (via `whisper_cpp_flutter_plus`; direct dev dependency for tests) | 3.0.8 | BSD-3-Clause | Copyright 2015, the Dart project authors |
| `llamadart` | 0.38.0 (direct dependency, Phase 4) | MIT | Copyright (c) 2024 Jhin Lee. Flutter/Dart llama.cpp bindings used only for the optional on-device intent model (GGUF load + JSON-schema structured output). Transitive: `archive` 4.8.3 (MIT), `dinja` 1.3.4 (MIT), `image` 4.15.1 (MIT), `posix` 6.5.4 (MIT), plus shared `ffi`/`http`/`crypto`/`path` above. |
| `http` (direct dependency, Phase 4; also transitive via plugins above) | 1.7.0 | BSD-3-Clause | Copyright 2014, the Dart project authors. Used by the intent-model downloader (`HttpLocalModelStore`). |

Notes:

- `sqlite3_flutter_libs` is intentionally **not** used (end-of-life); Drift
  uses `sqlite3` native assets instead.
- `url_launcher` is used only to open the system dialer via `tel:` after the
  user confirms a `dial_phone` assistant action. Android declares `VIEW` and
  `DIAL` `<queries>` entries for `tel:`; iOS uses standard `tel:` URL opening.
- `whisper_cpp_flutter_plus` provides the on-device whisper.cpp ASR bindings,
  the 16 kHz in-memory PCM recorder stream, and the resumable SHA-256-checked
  model download manager. The debug APK packages `libwhisper.so`,
  `libwhisper_flutter.so`, `libggml.so`, `libggml-base.so`,
  `libggml-cpu.so`, and `libparakeet.so` for `arm64-v8a`, `armeabi-v7a`, and
  `arm64-v8a` and `armeabi-v7a` only (the published plugin ships no x86_64 libs).
  The app uses transcription and PCM capture only; parakeet (shipped inside the
  plugin's MIT-licensed core) and Silero VAD are not invoked by app code. No
  speech model is bundled.
- **Emulator limitation:** because the published plugin is arm-only, an x86_64
  emulator without arm translation cannot transcribe and shows a graceful
  "Couldn't start the speech model" notice. Transcription is verified on real
  arm64 devices only. A local, gitignored fork adding `x86_64` to `abiFilters`
  exists outside the repo for emulator testing; it is deliberately **not**
  committed to keep the repository lean.
- `crypto` is a direct dependency: the plugin uses it for download
  verification, tests use it for digests, and model-file import (2026-12-29
  update) uses it to verify an imported file's SHA-256 at runtime.

## Downloaded speech models (not bundled)

Model files are **not** in this repository or in the APK/IPA. When the user
taps **Download** in the model manager (only when `FEATURE_VOICE=true`),
the app fetches one of the files below over HTTPS from Hugging Face, verifies
its SHA-256, and stores it in app-private storage. The source revision is
pinned in `app/lib/features/voice/domain/voice_model.dart`:

- Repository: `https://huggingface.co/ggerganov/whisper.cpp` (MIT)
- Revision: `5359861c739e955e79d9a303bcbc70fb988958b1`
- Upstream models: OpenAI Whisper (MIT); GGML conversions distributed by
  `ggerganov/whisper.cpp`
- Attribution shown in the app: `License: MIT · Source: ggerganov/whisper.cpp`

| File | Size (bytes) | SHA-256 | Language |
|---|---|---|---|
| `ggml-tiny.en.bin` | 77,704,715 | `921e4cf8686fdd993dcd081a5da5b6c365bfde1162e72b08d75ac75289920b1f` | English only |
| `ggml-base.en.bin` | 147,964,211 | `a03779c86df3323075f5e796cb2ce5029f00ec8869eee3fdfb897afe36c6d002` | English only |
| `ggml-small-q5_1.bin` | 190,085,487 | `ae85e4a935d7a567bd102fe55afc16bb595bdb618e11b2fc7591bc08120411bb` | Multilingual incl. Hindi (5-bit quantized) |

Sizes, SHA-256 values, and license tags were checked on 2026-12-27; re-verify
before changing the pinned revision or host.

## Downloaded intent model (not bundled, Phase 4)

When the user taps **Download model** in Settings → *On-device intent model*
(only on 6 GB-class devices passing the RAM gate, and only with
`FEATURE_LOCAL_MODEL` enabled), the app fetches over HTTPS from Hugging
Face, verifies size + SHA-256, and stores the file in app-private
`llm_models/` storage:

- Repository: `https://huggingface.co/unsloth/Qwen3-0.6B-GGUF` (Apache-2.0)
- Revision: `50968a4468ef4233ed78cd7c3de230dd1d61a56b`
- Base model: Qwen/Qwen3-0.6B (Apache-2.0)
- Attribution shown in the app: `License: Apache-2.0 · Source: unsloth/Qwen3-0.6B-GGUF`

| File | Size (bytes) | SHA-256 | Use |
|---|---|---|---|
| `Qwen3-0.6B-Q4_K_M.gguf` | 396,705,472 | `ac2d97712095a558e31573f62f466a3f9d93990898b0ec79d7c974c1780d524a` | Optional on-device intent proposals (schema-validated, confirm-before-execute) |
| `Notesmith-Lite-1.7B-Q4_K_M.gguf` | 1,099,627,776 | `c78b915d35c66828e4cb52f23fddf80c7c338c7acca9b462adbad935f5b2034a` | **Primary chat model** (fine-tuned for structured notes; base model by Liquid AI), rev `d79b7278e640c3fe41881b66a60104fcc2bd9e1e`, `JayKayDude/Notesmith-Lite-1.7B-GGUF`, LFM Open License v1.0 |
| `qwen2.5-1.5b-instruct-q4_k_m.gguf` | 1,117,320,736 | `6a1a2eb6d15622bf3c96857206351ba97e1af16c30d7a74ee38970e434e9407e` | Optional stronger model (6 GB+ RAM tier), rev `91cad51170dc346986eccefdc2dd33a9da36ead9`, `Qwen/Qwen2.5-1.5B-Instruct-GGUF`, Apache-2.0 |
| `Qwen3-1.7B-Q4_K_M.gguf` | 1,107,409,472 | `b139949c5bd74937ad8ed8c8cf3d9ffb1e99c866c823204dc42c0d91fa181897` | Optional strongest catalog model (6 GB+ RAM tier), rev `d7f544eead698dbd1f15126ef60b45a1e1933222`, `unsloth/Qwen3-1.7B-GGUF`, Apache-2.0 |

Size/SHA-256 re-verified against the Hugging Face tree API on 2026-12-31.
The Assistant model sheet also accepts a user-imported or HTTPS-URL GGUF
chat model (`custom-model.gguf`); those files carry no pinned checksum and
are verified by GGUF magic bytes only — license/source are the user's
responsibility.

## Development-only dependencies (not shipped in the app)

| Package | Version | License | Copyright / project |
|---|---|---|---|
| `flutter_test` | SDK | BSD-3-Clause | Copyright 2014 The Flutter Authors |
| `flutter_lints` | 6.0.0 | BSD-3-Clause | Copyright 2013 The Flutter Authors |
| `drift_dev` | 2.36.0 | MIT | Copyright (c) 2021 Simon Binder |
| `build_runner` | 2.17.2 | BSD-3-Clause | Copyright 2016, the Dart project authors |

## Cloud gateway backend (Phase 5, not shipped in the app)

`backend/` (owner-hosted FastAPI service; the app only talks to the
gateway, never to a provider) uses: `fastapi` (MIT), `uvicorn` (BSD-3-Clause),
`sqlalchemy` (MIT), `pydantic` (MIT), `httpx` (BSD-3-Clause),
`psycopg` v3 (LGPL-3.0 — server-side Postgres driver only, not linked into
the app), `redis` (MIT, optional rate-limit counters), and dev-only
`pytest` (MIT). Versions are pinned as floors in `backend/requirements.txt`;
see `backend/README.md` and `docs/phase5-decisions.md`. No provider key or
user content is stored by the gateway.

## Project-authored content

- `app/assets/faq/faq_en.json` — 19 offline FAQ entries written for this
  project (original content; no third-party text or assets).
- All Dart source and tests under `app/lib` and `app/test` — original code
  written for Local AI Notes (clean-room policy; see
  `docs/phase2-decisions.md`).
- `app/lib/features/voice/domain/voice_model.dart` and the Phase 3 UI copy —
  original code and text; model facts (sizes, hashes, license, source) come
  from the pinned Hugging Face repository metadata.

## Researched but NOT included (for future phases)

These were evaluated for later phases and are **not** part of the current
build. License tags were checked on 2026-12-26 (and 2026-12-27 for whisper
items) and must be re-verified before adoption:

- llama.cpp (MIT), ONNX Runtime (MIT), LiteRT-LM (Apache-2.0), sherpa-onnx
  (Apache-2.0) — candidate runtimes. **Update (Phase 4, 2026-12-31):**
  llama.cpp is now linked through `llamadart 0.38.0` (MIT) for the optional
  intent model only; ONNX Runtime/LiteRT-LM/sherpa-onnx remain unlinked.
  whisper.cpp and ggml are
  linked only through `whisper_cpp_flutter_plus` in Phase 3. Re-evaluated
  2026-12-29 for a Phravia-style multi-engine catalog (Moonshine MIT
  English-only sherpa exports; Parakeet TDT 0.6B CC-BY-4.0, no Hindi in
  v2/v3; IndicConformer MIT originals + unverified community sherpa CTC
  exports) — integration gated on multi-file bundle support and a device
  benchmark; see `docs/phase3-decisions.md` §10. Phravia itself is a
  closed-source reference app: strategy/ideas only, no code or assets.
- `llama_cpp_dart` (MIT), `flutter_gemma` (MIT), `onnxruntime` (MIT),
  `flutter_onnxruntime` (MIT) — candidate Flutter packages, not added.
  (`llamadart` was added in Phase 4; see the runtime table above.)
- `intfloat/multilingual-e5-small` (MIT), Gemma 4 E2B (Apache-2.0 as tagged
  on Hugging Face), SmolLM3-3B (Apache-2.0) — candidate models, not
  downloaded. (Qwen3-0.6B Q4_K_M GGUF **is** the Phase 4 intent model; see
  the downloaded-model table above.)
- `whisper_flutter_new` (GPL-3.0), `whisper_ggml` (LGPL-3.0 via ffmpeg-kit),
  Meta MMS ASR (CC-BY-NC), and model families tagged `other` (LFM2.5) or
  `gemma` (EmbeddingGemma) — require review or are excluded under the
  project's permissive-license policy. Device `SpeechRecognizer` was not used
  in Phase 3 (offline behavior cannot be guaranteed across OEMs).
- **Telegram TinyASR** (`TelegramMessenger/TinyASR`, evaluated 2026-12-29;
  see `docs/phase3-decisions.md` §9.2): English pack `en-es-it-pt.tzf.gz`
  (32,201,841 B) and Hindi pack `hi-mr-ur.tzf.gz` (31,845,582 B) publish
  strong accuracy at ~1/3–1/6 of comparable Whisper sizes, but the model
  and its Rust runtime are **GPL-3.0-or-later** and the `.tzf.gz` packs do
  not run in whisper.cpp (no Flutter plugin). **Excluded** under the
  permissive-only policy; not downloaded or linked.
- **TinyASR-GGUF** (`amx-community/TinyASR-GGUF`, evaluated 2026-12-29;
  see `docs/phase3-decisions.md` §9.3): community GGUF (`audiocpp`
  Zipformer) conversions of 12 TinyASR packs for **audio.cpp**
  (Apache-2.0 runtime, `main` branch only, no Flutter/Android binding).
  The converted weights are explicitly **GPL-3.0** and are not
  Whisper-architecture weights, so whisper.cpp cannot load them.
  **Excluded**; not downloaded or linked.
