# Third-Party Notices

Local AI Notes is built with Flutter and the open-source packages listed
below. All packages are used under their respective permissive licenses. The
full license text for each package is available in the package source
(pub.dev or the package's repository).

**Phase 2 status:** no inference model file, no speech model, and no native
LLM/ASR runtime is bundled or downloaded in this build. Model and runtime
choices for later phases are documented in `docs/phase2-decisions.md`.

Last updated: 2026-12-26 (Phase 2).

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

Notes:

- `sqlite3_flutter_libs` is intentionally **not** used (end-of-life); Drift
  uses `sqlite3` native assets instead.
- `url_launcher` is used only to open the system dialer via `tel:` after the
  user confirms a `dial_phone` assistant action. Android declares `VIEW` and
  `DIAL` `<queries>` entries for `tel:`; iOS uses standard `tel:` URL opening.

## Development-only dependencies (not shipped in the app)

| Package | Version | License | Copyright / project |
|---|---|---|---|
| `flutter_test` | SDK | BSD-3-Clause | Copyright 2014 The Flutter Authors |
| `flutter_lints` | 6.0.0 | BSD-3-Clause | Copyright 2013 The Flutter Authors |
| `drift_dev` | 2.36.0 | MIT | Copyright (c) 2021 Simon Binder |
| `build_runner` | 2.17.2 | BSD-3-Clause | Copyright 2016, the Dart project authors |

## Project-authored content

- `app/assets/faq/faq_en.json` — 19 offline FAQ entries written for this
  project (original content; no third-party text or assets).
- All Dart source and tests under `app/lib` and `app/test` — original code
  written for Local AI Notes (clean-room policy; see
  `docs/phase2-decisions.md`).

## Researched but NOT included (for future phases)

These were evaluated for later phases and are **not** part of the current
build. License tags were checked on 2026-12-26 and must be re-verified before
adoption:

- llama.cpp (MIT), whisper.cpp (MIT), ONNX Runtime (MIT), LiteRT-LM
  (Apache-2.0), sherpa-onnx (Apache-2.0) — candidate runtimes, not linked.
- `llamadart` (MIT), `llama_cpp_dart` (MIT), `flutter_gemma` (MIT),
  `onnxruntime` (MIT), `flutter_onnxruntime` (MIT) — candidate Flutter
  packages, not added.
- Qwen3 models (Apache-2.0), `intfloat/multilingual-e5-small` (MIT),
  `openai/whisper-small` (Apache-2.0), Gemma 4 E2B (Apache-2.0 as tagged on
  Hugging Face), SmolLM3-3B (Apache-2.0) — candidate models, not downloaded.
- `whisper_flutter_new` (GPL-3.0), Meta MMS ASR (CC-BY-NC), and model families
  tagged `other` (LFM2.5) or `gemma` (EmbeddingGemma) — require review or are
  excluded under the project's permissive-license policy.
