# Phase 2 — Local Assistant: Decisions & Clean-Room Notes

**Date:** 2026-12-26
**Scope:** Phase 2 of the Local AI Notes roadmap (rule parser, strict action
schema, confirmation-gated actions, bundled offline FAQ + keyword matcher,
Assistant UI). No voice, local LLM, embeddings, cloud AI, or sync work was
started; `FEATURE_LOCAL_MODEL`, `FEATURE_VOICE`, `FEATURE_CLOUD_AI`, and
`FEATURE_SYNC` all remain `false` by default.

This document records the two research questions that shaped Phase 2 and the
plan for later phases:

1. Which on-device inference engines, models, and license constraints fit the
   4 GB / 6 GB / 8 GB phone tiers.
2. What we borrow from existing notes apps and open-source projects — features
   and ideas only, never code — and how we keep the codebase clean-room.

---

## 1. Phase 2 assistant architecture

### 1.1 Routing order

Incoming assistant text is routed deterministically, with no network and no
model:

1. **Rule parser** (`lib/domain/assistant/rule_parser.dart`) — anchored,
   case-insensitive patterns for greetings, `help`, explicit `faq:` questions,
   and note/screen/dial commands.
2. **Local FAQ matcher** (`lib/domain/assistant/faq_matcher.dart`) — keyword
   and token-overlap scoring over the bundled `assets/faq/faq_en.json` catalog
   (19 entries; validated on load by `parseFaqCatalog`).
3. **Safe fallback** — explains what was not understood and suggests `help`.

The roadmap's later stages (on-device intent model → opt-in cloud → fallback)
slot in after step 2. During Phase 3+ the rule parser and FAQ matcher stay the
first, always-available offline path.

### 1.2 Action schema and confirmation rules

`lib/domain/assistant/assistant_action.dart` defines the only actions the
assistant may propose. Serialization is strict JSON with fixed wire names:

| Action | Wire name | Fields | Confirmation |
|---|---|---|---|
| Create note | `create_note` | `title`, `body?`, `tags?` | Required |
| Update note | `update_note` | `note_id`, `title?`/`body?`/`tags?` (at least one) | Required |
| Append to note | `append_to_note` | `note_id`, `text` | Required |
| Search notes | `search_notes` | `query` | Not required (read-only) |
| Delete note | `delete_note` | `note_id` | Required (destructive; soft-delete + Undo) |
| Summarize note | `summarize_note` | `note_id` | Not required (read-only) |
| Dial phone | `dial_phone` | `phone` | Required (destructive) |
| Open screen | `open_screen` | `screen` (`notes`, `assistant`, `settings`, `trash`, `pinned`, `archived`) | Not required |

Rules enforced by `AssistantAction.fromJson`:

- Unknown `action` values and any unknown field are rejected.
- Missing fields, wrong types, blank required strings, and oversized values
  are rejected (title 200, body 20,000, append text 5,000, query 200, tags
  20 × 40 chars, note ID 100).
- An action JSON object cannot smuggle `is_pinned`, `force`, etc. — every
  field must be on the action's allow-list.
- `update_note` with an explicit `tags` list keeps that list (including `[]`
  to clear tags); omitting `tags` leaves the note's tags unchanged.
- Phone numbers are limited to 3–15 digits with `+`, spaces, `-`, and
  parentheses only.
- `validated()` round-trips `toJson()` → `fromJson()` immediately before a
  confirmed action executes, so the UI cannot run an action that would fail
  the schema.

Assistant safety properties:

- Replies for mutating actions are **proposals** only. Nothing changes until
  the user taps the confirm button on that proposal card.
- Only one proposal can be pending at a time. Sending a new message cancels
  older pending proposals (`superseded`), cancelling leaves notes untouched.
- Note lookups only search active notes; ambiguous or missing targets produce
  note cards or an error instead of guessing.
- Delete uses the repository's soft delete and exposes an immediate **Undo**
  (restore); delete-all phrases such as "delete everything" never become a
  `delete_note` action and instead route to the Delete all data FAQ answer.
- Dial only opens the system dialer prefilled (`url_launcher`, `tel:`); it
  never places a call. `call help` explains when no `HELP_PHONE_NUMBER` is
  configured.
- Logging uses only `mode`/`status` metadata (`assistant.message_handled`,
  `assistant.action_proposed`, `assistant.action_confirmed`,
  `assistant.action_cancelled`, `assistant.action_failed`, `assistant.undo`,
  `assistant.undo_failed`); no message text, note titles, bodies, tags, IDs,
  queries, or phone numbers are logged.

### 1.3 Basic summary (no model)

`lib/domain/assistant/basic_summarizer.dart` is extractive and deterministic:
it picks the first meaningful sentences (max 3), checkbox/todo action lines
(max 5), frequent keywords (max 4), and a word count. It never generates new
text, so it cannot hallucinate. Phase 4 may add a model-backed summary, but
this extractive path remains the offline baseline.

### 1.4 Bundled FAQ

`assets/faq/faq_en.json` contains 19 short answers written for this project
(privacy, storage, offline use, backup, import, delete/restore, delete all,
pin/archive, tags, search, assistant capabilities, assistant local-only,
voice, languages, support, devices, free, summary, dial). The asset is loaded
with `cache: false` because the parsed guide is already cached by the
provider and Flutter's root-bundle string cache should not be shared across
test zones.

---

## 2. On-device inference engine decisions (for later phases)

Research inputs: `F:\Opencode_Project1\local-inference-model-research.md`
(Hugging Face file sizes and metadata measured 2026-12-26; pub.dev and
GitHub license checks done the same day). **No inference runtime, model file,
or model code is included in the app in Phase 2.** These are decisions for
Phases 3–4, to be re-verified before adoption.

### 2.1 Engine choices by job

| Job | Primary choice | License | Why | Optional upgrade |
|---|---|---|---|---|
| Text LLM (intent, summaries, titles) | **llama.cpp / GGUF** behind `LocalLlmService` FFI boundary | MIT | Widest quantized model choice, mature Q4/Q5/Q8 quantization, works fully offline; roadmap already locks llama.cpp behind an interface | **LiteRT-LM** (Apache-2.0) for GPU/NPU acceleration and Gemma 4 audio/vision |
| Speech-to-text | **Device SpeechRecognizer** first (guarded so it only runs offline), then **whisper.cpp** | Device API; whisper.cpp MIT | Device STT costs 0 MB and usually covers Hindi on Indian ROMs; whisper.cpp small (~250 MB) is the multilingual/Hindi fallback | Gemma 4 E2B native audio only on 8 GB tier (one model for LLM + ASR) |
| Embeddings | **ONNX Runtime** + **intfloat/multilingual-e5-small** (int8, ~40–60 MB) | ONNX Runtime MIT; model MIT | Smallest good multilingual model with Hindi; enough for semantic search over personal notes | `google/embeddinggemma-300m` (Gemma terms) only if we adopt the Google stack |

Flutter bindings verified on pub.dev/GitHub (candidate versions as of
2026-12-26 — pin and re-audit before adding):

- LLM: `llamadart` 0.37.0 (MIT), `llama_cpp_dart` 0.2.2 (MIT).
- LiteRT-LM: `flutter_gemma` 1.11.4 (MIT; package notice says it moved to
  `flutter_edge_ai`).
- ASR: `sherpa_onnx` 2.0.4 (Apache-2.0) — no Hindi model found, so it is not
  the primary Hindi path; `whisper_flutter_new` is **GPL-3.0 → do not use**.
- Embeddings: `onnxruntime` (MIT), `flutter_onnxruntime` (MIT).

### 2.2 Tier plan

Rule of thumb: model file × ~1.2–1.4 for runtime overhead; a 2.5 GB model
needs ~3–3.5 GB free RAM. Models must be **lazily downloaded into app storage
and never bundled in the APK/IPA**. Phase 2 ships **no models** on any tier —
the assistant works from rules + FAQ + extractive summaries on all phones.

| Device RAM | What ships / is offered | Model choices | Approx. AI download |
|---|---|---|---|
| **4 GB (floor)** | Always: rules + FAQ + keyword search + extractive summary. Optional light add-ons only after benchmark. | Optional Qwen3-1.7B Q4 (~1.1 GB) or LFM2.5-1.2B (~0.8 GB, license `other` → review terms first); optional whisper.cpp base/tiny; multilingual-e5-small int8 | ~1.3 GB if all optional pieces are installed |
| **6 GB (baseline)** | Recommended LLM tier | Qwen3-4B-Instruct-2507 Q4_K_M (2.5 GB, Apache-2.0) + whisper.cpp small (~250 MB) + multilingual-e5-small (~50 MB) | ~2.8 GB |
| **8 GB (AI pack)** | Single-model option | Gemma 4 E2B QAT q4_0 GGUF (3.35 GB) + mmproj (0.99 GB) + embeddinggemma-300m — one model covers text + audio; alternative: same Qwen3-4B + whisper stack | ~4.3 GB |

Model license notes (Hugging Face tags checked 2026-12-26; re-check
before any download integration and keep the model card/license with the
download metadata):

- Apache-2.0: `Qwen/Qwen3-0.6B-GGUF`, `Qwen/Qwen3-1.7B-GGUF`,
  `Qwen/Qwen3-4B-Instruct-2507`, `Qwen/Qwen3-4B-GGUF`,
  `google/gemma-4-E2B-it` and `google/gemma-4-E2B-it-qat-q4_0-gguf`,
  `unsloth/gemma-4-E4B-it-GGUF` (as tagged on HF), `SmolLM3-3B` (no Hindi —
  weak for India-first), `openai/whisper-small`.
- MIT: `intfloat/multilingual-e5-small`.
- Custom / `other`: `LFM2.5-1.2B-Instruct`, `LFM2.5-8B-A1B-GGUF`
  (Liquid AI license tag `other` — review before use);
  `google/embeddinggemma-300m` (Gemma terms, gated) — secondary.
- Rejected for size or language fit: gpt-oss-20b, Qwen3-14B/32B, Llama-3.1-8B
  (weak Indic), Gemma 4 26B-A4B, SmolLM3/Llama-3.2/English-only ASR, Meta MMS
  ASR (CC-BY-NC, non-commercial), SenseVoice/Moonshine (no Hindi).

Gate for Phase 3/4 integration: run the three-point spike on a real
Dimensity 6300 (or equivalent 6 GB) device before committing to tiers —
(1) Qwen3-1.7B Q4 tokens/sec + peak RSS, (2) Qwen3-4B-Instruct-2507 Q4_K_M
tokens/sec + peak RSS, (3) whisper.cpp small Hindi WER on real voice notes.
If a tier fails memory or latency, it falls back to the tier below and
ultimately to rules + FAQ.

---

## 3. Open-source survey and clean-room policy

### 3.1 Sources surveyed

Survey document: `F:\Opencode_Project1\similar-notes-app.md` (Play Store,
App Store, GitHub, official pricing pages). License review:

| Project | License finding | What we take |
|---|---|---|
| Joplin | GitHub API reports `NOASSERTION`; repository `LICENSE` confirms **AGPL-3.0-or-later** by default | Ideas only: markdown notes, tags, search, local-first backup, optional sync as a paid add-on. **No code.** |
| Standard Notes (`standardnotes/app`) | **AGPL-3.0** | Ideas only: end-to-end encryption emphasis, extensions, no lock-in. **No code.** |
| Logseq | **AGPL-3.0** | Ideas only: outliner/notes linking, local files. **No code.** |
| Obsidian | **Closed source** | Generic product ideas only (graph view, plugins, paid sync). **No code or assets.** |
| GhostNotes "Offline AI Notes" | Closed source (Play Store) | Feature ideas only: extractive summaries, to-do/keyword extraction, offline language packs, zero-account privacy. **No code.** |
| Otter / Evernote / Amplenote / NotterAI / Dragon Notes | Closed source / SaaS | Product-level lessons only (e.g. action items, templates, cloud opt-in with credits). **No code.** |

Runtime/framework projects (for future phases):

| Project | License | Status |
|---|---|---|
| llama.cpp | MIT | Approved primary LLM runtime (via FFI later) |
| LiteRT-LM | Apache-2.0 | Approved optional runtime upgrade |
| google-ai-edge/gallery | Apache-2.0 | Reference for on-device UX only |
| vLLM | Apache-2.0 | Server-side reference for Phase 5, not a phone runtime |
| sherpa-onnx | Apache-2.0 | Approved for English/realtime ASR experiments |
| ONNX Runtime | MIT | Approved embeddings runtime |
| whisper.cpp | MIT | Approved ASR fallback |
| whisper_flutter_new | **GPL-3.0** | **Blocked** — never add to this repo |
| Meta MMS ASR models | **CC-BY-NC** | **Blocked** — non-commercial |
| Joplin / Standard Notes / Logseq code | **AGPL-3.0** | **Blocked** — never copy code into this repo |

### 3.2 Policy

1. **Features and ideas are fair game; code is not.** Every line in this repo
   is written originally for Local AI Notes against public specs and our own
   designs. No code, assets, copy, icons, or text snippets are copied from any
   closed-source app or any AGPL/GPL project.
2. **Permissive dependencies only** (MIT, BSD-2/3-Clause, Apache-2.0,
   ISC) for anything that ships in the app. License text and attribution must
   be recorded in `THIRD_PARTY_NOTICES.md` before a dependency is merged.
   GPL/AGPL/CC-NC dependencies and model licenses must be explicitly reviewed
   and rejected unless the project owner changes this policy.
3. **Model licenses are tracked per model.** No model binary is bundled in the
   app. When Phase 3 adds downloads, each model manifest must record the
   model's license and source URL, and only permissive (Apache-2.0/MIT) models
   are offered by default; `other`/custom-licensed models need an explicit
   review.
4. **Clean-room hygiene:** when implementing a feature inspired by another
   app, write it from the feature description and our own tests; do not open
   their source while coding, do not copy naming/strings/UI assets, and record
   the source of the idea in this document.

### 3.3 Features adopted so far (and where)

| Idea (source) | How Local AI Notes implements it |
|---|---|
| Extractive summaries, to-do and keyword extraction (GhostNotes) | `BasicSummarizer` — original code; first sentences, checkbox/todo lines, frequent keywords, word count; no generation. |
| Offline FAQ / no-account privacy (GhostNotes, Standard Notes) | Bundled FAQ authored for this project + keyword matcher; privacy strip in Assistant UI. |
| Command-style assistant with visible actions (Obsidian-style command palette, notes-app quick actions) | Rule parser → proposal card → confirm/cancel; one pending action; Undo bar for deletes. |
| Tags, search, categories/templates (Evernote, Joplin, Amplenote) | Already in Phase 1 (tags, FTS5, views); Phase 2 adds search/open/summarize from chat. |
| Backup/import as a local JSON document (Joplin local-first ethos) | Phase 1 Settings export/import; no cloud involved. |
| Safe soft-delete with undo and trash (Evernote/Joplin concepts) | Phase 1 repository soft delete/restore; Phase 2 assistant delete + Undo. |

---

## 4. Dependencies added in Phase 2

| Addition | Version | License | Purpose / notes |
|---|---|---|---|
| `url_launcher` (with Android/iOS platform packages) | ^6.3.3 | BSD-3-Clause (Flutter Authors) | Opens the dialer with `tel:` only after a confirmed `dial_phone` action; never places calls. Android manifest declares `VIEW` + `DIAL` `<queries>` for `tel:`. |
| `assets/faq/faq_en.json` | — | Original project content | 19 offline FAQ entries; ~small text asset only. |
| `HELP_PHONE_NUMBER` build define | — | — | Optional support line for `call help`; empty by default so no number is hard-coded. |

No model binaries, no native inference libraries, and no copyleft code were
added. See `../THIRD_PARTY_NOTICES.md` for the full attribution list.

---

## 5. What is intentionally NOT in Phase 2

- No voice capture, permissions, or speech models (Phase 3).
- No embeddings, semantic search, or on-device LLM loading (Phase 4).
- No cloud API calls, accounts, credits, or PII redaction pipeline (Phase 5).
- No sync worker or outbox sender (Phase 6).
- Assistant chat history is in memory only and is not persisted.
- No new Drift schema migration was needed; Phase 2 uses the existing
  repository/provider interfaces unchanged.
