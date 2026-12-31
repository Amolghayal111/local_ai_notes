# Phase 4 Decisions — Smart On-Device

Date: 2026-12-31. Scope: semantic FAQ/notes matching, a small device-gated
on-device intent model with deterministic fallback, and the 4 GB-class
performance posture. Cloud AI (Phase 5) and sync (Phase 6) are unchanged and
stay off.

## 1. What shipped

1. **Semantic text index (always on, no download)** —
   `lib/domain/search/text_embedding.dart` (`SemanticTextIndex`):
   TF-IDF vectors over word unigrams/bigrams plus character 3/4-grams,
   compared with cosine similarity, plus a fuzzy token-coverage score
   (normalized Levenshtein per token, match threshold 0.55).
   - Notes search (`DriftNotesRepository`): FTS5 still runs first; only when
     it returns nothing does the fallback rank the same view/tag-filtered
     rows by coverage (majority of query tokens must fuzzy-match, `> 0.5`),
     then cosine. Split-term queries ("annual eggs" across two notes)
     correctly return nothing.
   - FAQ matcher (`FaqMatcher`): keyword/question scoring unchanged, now
     boosted by `2.0 * cosine + 1.5 * fuzzyCoverage`; a semantic-only match
     is accepted at cosine >= 0.45 or fuzzy coverage >= 0.6. This makes
     typo/joined-word questions ("How do I bakup my notes?") match offline.
   - Assistant note lookup: token scoring first; semantic fallback
     (coverage >= 0.5) when exact scoring finds nothing.
   Deliberately **not** a neural embedding model: a downloaded
   multilingual-e5-small-style ONNX model can replace the index behind the
   same call sites later. Character grams/levensthein are script-agnostic,
   so Devanagari (Hindi) text works without an English-only tokenizer.

2. **On-device intent model (optional, device-gated)** —
   `feature_flags.localModel` (on by default, `--dart-define=FEATURE_LOCAL_MODEL=false`
   opts out) + RAM gate + explicit download:
   - Router order is now: rules → FAQ (keyword+semantic) → intent model →
     fallback. The model is consulted **only** when rules and FAQ miss.
   - Model: Qwen3-0.6B Q4_K_M GGUF from `unsloth/Qwen3-0.6B-GGUF` pinned to
     revision `50968a4468ef4233ed78cd7c3de230dd1d61a56b`, Apache-2.0,
     396,705,472 bytes, SHA-256
     `ac2d97712095a558e31573f62f466a3f9d93990898b0ec79d7c974c1780d524a`
     (re-verified against the HF tree API on 2026-12-31).
   - Runtime: `llamadart 0.38.0` (MIT, Copyright (c) 2024 Jhin Lee) wrapping
     llama.cpp. Only the GGUF chat + JSON-schema structured output path is
     used (`enableThinking: false`, `maxTokens: 180`, temp 0, 30 s timeout).
   - Safety: the JSON schema restricts output to id-free actions
     (`create_note`, `search_notes`, `dial_phone`, `open_screen`, `none`);
     output is type-checked and re-validated with `AssistantAction.validated()`
     before use. Mutating/external proposals still go through the existing
     confirmation UI — the model cannot execute anything itself. Every
     failure (load, timeout, schema, dispose) collapses to `null` =
     "no proposal", so rules/FAQ/fallback always remain available.
   - RAM gate: total device RAM >= 5,000,000,000 bytes (nominal 6 GB class)
     is required to download **and** to construct the service. RAM comes
     from a platform channel (`local_ai_notes/device`,
     `getTotalMemoryBytes`): Android `ActivityManager.MemoryInfo.totalMem`,
     iOS `ProcessInfo.physicalMemory`. Unknown RAM = gate closed.
   - Download: explicit tap only, HTTPS, into app-support `llm_models/`,
     `.part` file, SHA-256 + exact size verified before the file becomes
     visible as installed; cancel and delete remove both files. Settings
     shows the state machine (checking / gate-blocked with detected RAM /
     download progress + cancel / installed / failed+retry / delete with
     confirmation). Nothing is bundled in the APK.

3. **Feature flag posture:** `FEATURE_LOCAL_MODEL` defaults to `true`
   (opt-out with `=false`), matching the Phase 3 voice default.
   `FeatureFlags.disabled` (previews/tests) turns everything off explicitly.
   `FEATURE_CLOUD_AI` and `FEATURE_SYNC` remain `false` by default.

## 2. Privacy / logging

- Semantic index is computed in memory from on-device text; nothing leaves
  the device. No embeddings are persisted (rebuilt per query over the
  visible rows; FAQ index is built once per matcher).
- Intent-model events are metadata only: `ai.local_model_download`
  (feature/mode=model id/phase/status/duration_ms),
  `ai.local_model_download_failed` (status = error kind),
  `ai.local_model_delete`, `ai.local_model_delete_failed`.
- `LlamaIntentService` has no logger: user text, prompts, and model output
  never leave the class and are never logged.

## 3. Performance posture (4 GB class)

- 4 GB devices: semantic search + rules/FAQ only. The intent model cannot
  be downloaded or constructed (RAM gate), so no OOM risk from it.
- The semantic fallback only runs when FTS/token scoring returns nothing,
  and only over the already-filtered visible rows.
- Not yet measured on a physical 4 GB device: intent-model latency/memory
  on a real 6 GB phone (Dimensity 6300 profile) still needs hardware.

## 4. Alternatives considered / rejected for now

- **Bundled MiniLM embeddings (ONNX):** would need an ONNX runtime
  dependency and a bundled/downloaded encoder; the TF-IDF index covers the
  typo/joined-word cases offline with zero download. Revisit if semantic
  quality on real Hindi/English queries is insufficient.
- **FunctionGemma-style intent model (~300 MB, roadmap candidate):** the
  Qwen3-0.6B Q4 model is similar in size, Apache-2.0, and already served
  well by llamadart's JSON-schema output. FunctionGemma remains a fallback
  candidate if Qwen3 quality/latency disappoints on device.
- **Always-load the model at app start:** rejected; lazy load on first
  unmatched request keeps cold start light on low-RAM phones.

## 5. Pending owner decisions / verification gaps

- Real-device check on a 6 GB+ physical phone: download the model, measure
  load latency, first-token latency, peak memory, and proposal quality for
  typical phrasings (create/search/dial/open + `none` discipline).
- Whether `FEATURE_LOCAL_MODEL` should stay default-on once measured, or
  move to the (existing) manual Settings download with the flag default off.
- iOS build/run remains unverified (no macOS/Xcode); the RAM channel and
  llamadart iOS path are implemented but unexercised.
- The x86_64 emulator has 2 GB RAM, so the gate correctly blocks there:
  emulator verification covers the gate-blocked UI, semantic search, and
  fallback paths, not real model inference.

## 6. Update (2026-12-31): Assistant FAQ button, model sheet, catalog tiers, model summaries

- **FAQ button (top of Assistant):** a small `?` button opens a dialog
  listing only the bundled saved questions; tapping a question expands its
  saved answer. No chat/network involved (`faq_item_<id>` tiles).
- **Model button/sheet (top of Assistant):** shows detected RAM, the
  active model, and RAM-tiered recommendations — Qwen3-0.6B Q4 (fastest,
  ≥5 GB detected), Qwen2.5-1.5B-Instruct Q4 and Qwen3-1.7B Q4 (≥6 GB
  detected; largest fitting badged "Best for your phone"). Catalog picks
  were re-verified against the HF tree API on 2026-12-31 (sizes/SHA-256/
  Apache-2.0 in `LocalModelCatalog` + `THIRD_PARTY_NOTICES.md`). The app
  itself stays offline, so the catalog is a dated curated snapshot rather
  than a live daily fetch.
- **Import / via URL:** the sheet also offers "Import from storage"
  (system picker, `.gguf` only) and "Download via URL" (HTTPS only) into a
  `custom-model.gguf` slot. Custom files have no pinned checksum; they are
  verified by GGUF magic bytes (>1 MB) before use, picker cache copies are
  deleted after import, and the "Which models work?" dialog lists what
  works (llama.cpp chat GGUF, Q4_K_M sweet spot, fits RAM with headroom)
  and what does not (whisper `.bin`, `.safetensors`/`.onnx`, embedding/
  vision/audio GGUFs, oversized models).
- **Model-powered summaries:** `IntentModelService.summarize(text)` runs
  fully on-device (note text capped at 6,000 chars, never logged). The
  summarize command and model-proposed `summarize_note` actions prefer the
  model summary ("AI summary … (on-device model)") and fall back to the
  extractive summarizer on any failure. Other note help routes through the
  existing validated actions (create/search/open/dial/summarize).
- **Verification:** widget tests cover the FAQ dialog, sheet badges,
  catalog download, import, URL validation, info dialog, and low-RAM
  disabled states; controller tests cover per-model RAM gates and the
  invalid-model error; store tests cover custom GGUF verification. Real
  phone (`d4a1481a`, CPH2707, arm64, ~7.7 GB detected) smoke: see
  `build.md` post-Phase-4 update.
