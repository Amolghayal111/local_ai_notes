# Local AI Notes — Tight Build Roadmap (Read First)

> **Purpose:** Source-of-truth plan for building **Local AI Notes**. Before implementation, read this file and execute the current phase only. Update this file only when the user asks.

## 0. Product Snapshot (Locked)

- **App name:** Local AI Notes
- **Platforms:** Android + iOS (Flutter). Development starts on Windows.
- **Core promise:** A fast, offline-first notes app where users can always type/manage notes manually, and optionally use AI (on-device first, cloud opt-in) to capture, organize, search, and act on notes.
- **Positioning:** Privacy-first, low-RAM friendly, India-first usability, no ads.

### Non-negotiables
- **Offline-first:** Notes CRUD/search works with no network.
- **User-first:** Manual notes are first-class; AI never blocks core flows.
- **Privacy-first:** Audio never leaves device. Cloud AI is opt-in, minimum text only, redacted server-side.
- **Low-end friendly:** Core app usable on 4–6 GB Android phones (budget baseline: Dimensity 6300 / SD 4 Gen 2 class).
- **No dark patterns:** No ads, no forced login, no forced cloud, no training on user data.

## 1. Defaults (Confirmed)

These defaults are locked unless the user changes them later:

1. **Language (MVP):** English-first UI/ASR/FAQ; architecture multilingual-ready (Hindi/Indic later).
2. **Voice (MVP):** Push-to-talk dictation + editable transcript. No always-listening. No barge-in/TTS required in MVP (TTS optional toggle only if trivial).
3. **Delivery order:** Local-only MVP first. Design cloud interfaces now; build backend only at Phase 5.
4. **Auth:** No login for local-only use. Login only when cloud sync/credits are enabled.
5. **Models:** Bundle only tiny FAQ/help assets. Download ASR/LLM/TTS/speaker models on demand with size, checksum, consent, delete option.
6. **Cloud default:** DeepSeek-Flash-class model behind our own gateway; premium tier later (GPT/Gemini/Claude-class). App never calls providers directly.
7. **Min OS targets:** Android 8.0+ (API 26), iOS 15+.

## 2. MVP Scope (Tight Cut Line)

### MVP = Ship This
- Notes CRUD: create, edit, delete, restore, permanent delete, pin/archive, tags.
- Local storage: Drift/SQLite + migrations + FTS search + filters + recent notes.
- Autosave, undo for delete, empty/loading/error states.
- Local assistant panel (chat-like): rule-based intents + FAQ matching (local).
- Actions (confirmed before execution): create note, append/edit note, search/open note, show FAQ answer, dial help number.
- Voice: push-to-talk -> on-device ASR -> transcript -> user edits/confirms -> save.
- Settings: AI mode (On-device only default), voice on/off, model downloads, export/import, delete local data.
- Privacy: no audio storage, no cloud required, no note content in logs/telemetry.

### MVP = Not This (defer)
- No cloud sync, no login, no multi-device.
- No always-on mic/wake word, no barge-in, no speaker verification.
- No cloud LLM, no credits/paywall UI (only feature-flag plumbing).
- No multi-doc RAG, no team sharing, no B2B/API.

### MVP Exit Criteria (Definition of Done)
- User can install and manage notes fully offline.
- User can dictate a note and save it offline.
- Local assistant handles top FAQs and basic commands safely.
- Destructive actions require confirmation.
- `flutter analyze` + unit/widget tests pass; basic Android smoke test passes.
- No raw note/audio content in logs.

## 3. Tech Stack (Locked Defaults)

| Layer | Default | Notes |
|---|---|---|
| App | Flutter (stable), Dart, Material 3 | Feature-first structure |
| State | Riverpod | UI state separate from services |
| Routing | go_router | Simple deep-linkable screens |
| Local DB | Drift + SQLite (FTS5) | Single DB, migrations tested |
| Secure storage | flutter_secure_storage | Tokens/keys/embeddings refs only |
| IDs | UUID (client-generated) | Sync-safe |
| On-device LLM | Small GGUF model via llama.cpp FFI (behind `LocalLlmService`) | Device-tier gated |
| ASR/TTS/VAD/Speaker | ONNX Runtime Mobile / platform channel (behind interfaces) | Swappable |
| FAQ | Bundled FAQ JSON + precomputed embeddings + keyword fallback | <100ms local |
| Backend (Phase 5) | FastAPI + PostgreSQL + Redis | Auth, credits, redaction, routing |
| Cloud AI | DeepSeek-Flash default, premium provider adapters later | Server-side only |
| Analytics/crash | Opt-in, minimal, no content | Kill switch |

## 4. Architecture (Build Rules)

```text
app/lib/
  core/            (config, errors, logging, utils)
  domain/          (entities, usecases, service interfaces)
  data/            (drift db, repositories, mappers, sync/outbox)
  services/        (ai, speech, privacy, platform implementations)
  features/        (notes, search, assistant, voice, settings, billing, sync)
  app.dart / main.dart
```

**Rules:**
- UI -> use cases/providers -> repositories/services interfaces. No direct DB/model calls from widgets.
- Every model/runtime/provider behind an interface + feature flag.
- All mutations local-first; DB write + outbox in one transaction.
- Strict JSON schema for AI actions; validate before executing.
- Confirm before destructive actions (`delete`, `dial`, cloud-send on sensitive flows as needed).

## 5. Data Model (Minimum)

- **notes:** `id, title, body, created_at, updated_at, deleted_at?, is_pinned, is_archived, source(manual|voice|ai), version`
- **tags / note_tags**
- **outbox_events:** `id, entity_type, entity_id, op, payload_json, base_version, status, retry_count, last_error?, created_at`
- **faq_items:** `id, question, answer, locale, tags, embedding_blob?, active`
- **model_assets:** `id, type, version, size_bytes, sha256, path, status, device_tier`
- **settings:** `ai_mode, privacy_mode, voice_enabled, tts_enabled, locale, cloud_consent_at?, trial_started_at?`
- **usage_ledger:** local record of cloud requests/credits used (metadata only)
- **audit_events:** consent/export/delete/cloud-request metadata (no content, no audio)

**DB rules:** UUID PKs, soft-delete notes, FTS5 on title/body, tested migrations, transactional writes.

## 6. Assistant & AI Design

### Router order (deterministic-first)
1. **Rule/command parser** (fast, safe).
2. **FAQ local match** (keyword/embedding).
3. **On-device intent model** (small, schema-validated JSON).
4. **Cloud LLM (opt-in only)** for heavy tasks.
5. **Fallback** with suggestions.

### Initial action schema
`create_note`, `update_note`, `append_to_note`, `search_notes`, `delete_note(confirm)`, `summarize_note`, `dial_phone(confirm)`, `open_screen`.
- Reject unknown fields/actions.
- Show user what will happen before executing.

### Model candidates (verify before integration)
| Capability | Candidate | Size target | Use |
|---|---|---:|---|
| FAQ/embed | MiniLM-class / bundled vectors | 20-30 MB | local semantic FAQ/search |
| Intent | FunctionGemma-style small model | ~300 MB | NL -> action JSON |
| ASR | VoxNexus-en (or multilingual later) | 26-254 MB | voice to text |
| TTS (optional) | Phonon small | 12-64 MB | text to speech |
| Speaker/pVAD (V1+) | MECT/ECAPA + pVAD | 10-170 MB | safety/barge-in |

**Device tiers:**
- **4 GB:** rules + FAQ + small ASR only (default). No big LLM.
- **6 GB:** + small intent model / small TTS.
- **8 GB+/flagship:** premium local models optional.

## 7. Phased Execution Plan

### Phase 0 — Foundation (Week 1) — COMPLETE (see `build.md`)
- [x] Create Flutter app in `app/` named "Local AI Notes" (Android/iOS).
- [x] Add lint/format/test setup, Riverpod, Drift, go_router, secure storage, feature flags.
- [x] Build app shell: Notes list, editor, assistant panel placeholder, settings.
- [x] Add logging/error boundary (no sensitive content).
**Exit:** app runs on Android; `flutter analyze` + `flutter test` pass.
**Status:** Complete. Verification and handoff notes are in `AI_Notes1/build.md`.

### Phase 1 — Local Notes MVP (Week 1-2) — COMPLETE (see `build.md`)
- [x] Drift schema/migrations: notes/tags/outbox/settings.
- [x] CRUD + pin/archive/trash/restore + tags + FTS search + autosave.
- [x] Export/import local backup (JSON).
**Exit:** full offline CRUD/search persists after restart; migration test passes.
**Status:** Complete. Verification and handoff notes are in `AI_Notes1/build.md`.

### Phase 2 — Local Assistant (Week 2-3) — COMPLETE (see `build.md`)
- [x] Rule parser + action schema + confirmations.
- [x] Bundled FAQ + local matcher (keyword first).
- [x] Assistant UI actions: create/search/open/summarize-basic/dial(confirm).
**Exit:** common commands/FAQs work offline; no destructive action without confirm.
**Status:** Complete. Verification, license/engine decisions, and handoff notes are in `AI_Notes1/build.md` and `AI_Notes1/docs/phase2-decisions.md`.

### Phase 3 — Voice MVP (Week 3-4) — IMPLEMENTED (real-device ASR check pending)
- [x] Push-to-talk mic flow + permissions.
- [x] On-device ASR integration + transcript editor + save.
- [x] Model download manager (size/checksum/progress/delete).
**Exit:** dictate -> transcript -> edit -> save works offline; no audio stored/sent.
**Status:** Implemented; `FEATURE_VOICE` stays off by default and gates every voice UI/route. Verified by automated tests (171 total, incl. model import/URL + info guidance added 2026-12-29; TinyASR evaluated and rejected — GPL-3.0 + non-whisper.cpp runtime, see phase3-decisions §9) and emulator smoke for gated UI plus real model download/checksum/install/delete; the x86_64 emulator cannot run the arm-only whisper libs. On-device transcription, the Dimensity 6300 / 6 GB benchmark, and Hindi WER still need a physical arm64 device. Details and pending owner decisions are in `AI_Notes1/docs/phase3-decisions.md` and `AI_Notes1/build.md`.

### Phase 4 — Smart On-Device (Week 5-6) — IMPLEMENTED (real-device model check pending)
- [x] Semantic FAQ/notes embeddings.
- [x] Small intent model (device-gated) + fallback.
- [x] Perf checks on 4 GB device.
**Exit:** no OOM/crash in normal flows; fallback works.
**Status:** Implemented 2026-12-31. Semantic matching is a local TF-IDF + fuzzy-token index (no download, works for typos/joined words/Devanagari) behind FTS/keyword scoring in notes search, FAQ matching, and assistant note lookup. The intent model (Qwen3-0.6B Q4_K_M GGUF, Apache-2.0, 396,705,472 B, SHA-256 pinned) runs via `llamadart 0.38.0` (MIT), is downloaded only on explicit tap in Settings, is RAM-gated to 6 GB-class devices (>= 5 GB detected), returns only schema-validated id-free actions through the existing confirmation flow, and falls back to rules/FAQ on any failure. `FEATURE_LOCAL_MODEL` defaults on (opt out with `=false`); 4 GB devices get semantic search only, so the model cannot OOM them. Verified by automated tests (212 total) and emulator smoke (2 GB emulator correctly shows the gate; typo semantic search works); real 6 GB device latency/memory/quality, iOS, and the Dimensity-6300-class benchmark remain pending. Details in `AI_Notes1/docs/phase4-decisions.md` and `AI_Notes1/build.md`.

#### Candidate on-device models researched 2026-12-31

Owner-researched shortlist for notes/chat on ~1.5 GB active RAM (all GGUF Q4 unless noted). Verify exact repo, size, SHA-256, and license on Hugging Face before adding any row to the shipped catalog in `local_model_catalog.dart`. **Adopted as primary chat model:** Notesmith-Lite-1.7B (see Phase 4 update).

Notes-specialized:
| Model | Size (Q4) | What it does |
|---|---|---|
| JayKayDude/Notesmith-Lite-1.7B | ~1.1 GB GGUF Q4_K_M | Fine-tuned for structured notes: short summary, topic sections, decisions, action items; voice memos/conversations/lectures; ~5,000 training examples incl. note updates/edits/classification. **Primary chat model (adopted).** |
| llmware/slim-summary-tiny | 1.1B (~700 MB) | Structured summary points as function calls |
| DISLab/SummLlama3.2-3B | 3B (~1.8 GB) | DPO summarizer, 100K+ examples, 7 domains |
| prithivMLmods/Llama-Chat-Summary-3.2-3B | 3B (~1.8 GB) | Context-aware long conversation/text summaries |
| evanto/llama32-1b-xsum-summarizer | 1B + LoRA (~700 MB) | Compact paragraph summaries |
| Falconsai/text_summarization | T5-small 60M | Tiny fast extractive-style summaries (not GGUF chat; would need a different runtime) |

General small models:
| # | Model | Size (Q4) | Best for | Notes |
|---|---|---|---|---|
| 1 | Qwen3 1.7B | ~1.1 GB | Best overall quality | In catalog |
| 2 | Gemma 3 1B | ~720 MB | Lightest "good enough" | Fast short outputs, quick notes |
| 3 | Llama 3.2 1B | ~800 MB | Long context | 128K context (needs ctx > 2048 in app) |
| 4 | LFM2.5 1.2B | ~700–900 MB | Fastest on CPU | ~70 tok/s on Snapdragon (claimed) |
| 5 | SmolLM2 1.7B | ~1.1 GB | Quality per MB | Beats Llama 3.2 1B (claimed) |
| 6 | Qwen3.5 0.8B | ~810 MB | Tiny + multimodal | 256K context, vision variant exists |
| 7 | Qwen2.5 1.5B | ~1.0 GB | Multilingual | Good Hindi/English mixed notes; in catalog |
| 8 | LFM2 700M | ~300–500 MB | Ultra-light | Basic summarization on 3 GB phones |
| 9 | Qwen2.5 0.5B | ~300 MB | Smallest usable | Keyword extraction, short rewrites |
| 10 | Gemma 2 2B | ~1.6 GB | Borderline max | Only with short context (≤2K) |

Catalog policy: pinned revision + exact size + SHA-256 + recorded license for every downloadable model; RAM tiers are minimum *detected* RAM (5 GB fastest tier, 6 GB primary/large tier). Already shipped: Notesmith-Lite-1.7B Q4_K_M (primary, LFM Open License v1.0), Qwen3-0.6B Q4_K_M, Qwen2.5-1.5B-Instruct Q4_K_M, Qwen3-1.7B Q4_K_M (Apache-2.0). Custom user GGUFs via Import/URL are magic-verified only.

### Phase 5 — Cloud AI Gateway (V1) — IMPLEMENTED (production hosting pending)
- [x] FastAPI backend: auth, rate limits, credits, provider routing.
- [x] PII redaction + short-TTL rehydrate + redacted logs.
- [x] Consent UI, credit ledger, trial, usage screen.
**Exit:** opt-in cloud works; only selected text sent; credits/trial enforced.
**Status:** Implemented 2027-01-02. Backend in `AI_Notes1/backend/` (FastAPI + SQLAlchemy; Postgres via `DATABASE_URL` in prod, SQLite in dev, optional Redis rate-limit counters): email-OTP auth with rotating refresh tokens, metadata-only credit ledger, free 100 credits/mo + one-time 1,000-credit/30-day trial, summarize charged 2/5/10 by length only on provider success, and an OpenAI-compatible provider adapter (DeepSeek default; keys server-side only) with a deterministic mock for dev/tests. PII (email/phone/PAN/Aadhaar/IFSC/Luhn-valid cards) is redacted to placeholders before the provider call and rehydrated after, mapping discarded per request; logs on both sides carry only event names + credit counts. Client: `FEATURE_CLOUD_AI` stays **off by default** and additionally requires `CLOUD_GATEWAY_URL`; Settings → Cloud AI (`/settings/cloud`) handles OTP sign-in, consent (withdraw as easy as grant), balance/trial, and the usage ledger. Assistant router order is rules → FAQ → on-device model → **cloud summarizer** → extractive fallback, sending only the chosen note's text and only with consent. Local DB schema v2 adds a metadata-only `usage_ledger` mirror. Verified: 13 backend pytest tests + live uvicorn OTP→consent→summarize smoke (mock provider), 264 Dart tests, analyze clean, debug APK builds. Not yet: real provider key/hosting/TLS/SMTP, payments (admin grant only), provider DPA/ZDR, iOS. Details in `AI_Notes1/docs/phase5-decisions.md`, `AI_Notes1/backend/README.md`, and `AI_Notes1/build.md`.

### Phase 6 — Sync (V1)
- [ ] Outbox worker + idempotent sync + conflict handling.
- [ ] Optional login only for sync/cloud.
**Exit:** two-device offline/online sync passes conflict tests.

### Phase 7 — Release Hardening
- [ ] Privacy policy/terms/DPDP consent/deletion UX.
- [ ] Security/perf/accessibility/store release.
**Exit:** release checklist green.

## 8. Security, Privacy & DPDP (Must-Haves)

- [ ] On-device-only mode always available.
- [ ] Per-feature cloud consent; withdrawal as easy as grant.
- [ ] Audio never stored/sent; speaker embedding only in OS secure storage.
- [ ] TLS 1.3 to our backend; provider keys only on server.
- [ ] PII redaction before any third-party model call; redacted logs only.
- [ ] AES-256 at rest (server), encrypted backups, least-privilege access.
- [ ] Delete/export data flow; deletion confirmation log.
- [ ] DPA/ZDR per provider before production; breach runbook (72-hour readiness).

## 9. How You Can Earn (Practical, Steady)

### Core model: Free app + paid cloud AI (best fit)
**Free forever (trust builder):** unlimited notes CRUD, local search, local FAQ/rules, on-device voice/AI features, no ads.
**Paid:** only cloud AI usage (heavy summarization/rewrite/RAG/premium models) via credits/subscription.

### Recommended pricing (India-first, configurable)
| Plan | Price (default) | What user gets | Your goal |
|---|---:|---|---|
| Free | ₹0 | Unlimited notes + on-device AI + 100 cloud credits/mo | Adoption/trust |
| Pro | ₹199/mo or ₹1,999/yr | 1,000 cloud credits/mo, cloud sync (V1), faster queue | Main revenue |
| Pro+ | ₹499/mo or ₹4,999/yr | 5,000 credits/mo, premium models, long-doc/RAG | Power users |
| Top-up | ₹99/500 credits, ₹299/2,000 | Extra credits, no plan change | Overage revenue |
| 1-month trial | Free (once) | 1,000 credits for 30 days, no card required | Conversion |

**Credit guide (simple):** short cloud query = 1 credit; note summary = 2; long RAG/doc analysis = 5-20 (premium costs more). On-device actions = 0 credits.

### Why this can be profitable
- Most daily actions run on-device (near-zero marginal cost).
- Cloud cost is variable and metered; default cheap model keeps COGS low.
- Example: 300 tokens cloud request can cost fractions of a rupee/cent; subscription + caps protect margin.
- Use server-side credit reservation, rate limits, and hard caps to prevent abuse.

### Steady revenue playbook
1. **Launch (MVP):** free, no paywall. Build trust and retention.
2. **V1 cloud launch:** 30-day trial (1000 credits) + soft upgrade prompts at 50/80/100% usage.
3. **Conversion drivers:** "Summarize long note", "Clean up messy voice note", "Analyze multiple notes" (cloud-only premium actions).
4. **Retention:** annual plans (2 months off), streak/useful weekly recap, reliable offline experience.
5. **Expansion:** Pro+ for premium models; top-ups for occasional heavy users.
6. **B2B (later):** team/family plan (₹799/mo default idea), white-label for field notes/helpdesks/coaches/clinics with privacy-first pitch.
7. **API (later):** paid API access for business workflows; charge per 1k requests/credits.

### Revenue targets (realistic tracking)
- Track: DAU, notes created/user/week, assistant uses, trial starts, trial->paid %, ARPU, cloud cost/user, gross margin, churn.
- Early goal: 3-5% free->paid, >70% gross margin after app-store fees/support.
- Do **not** rely on ads or selling data.

### Pricing/packaging guardrails
- Never paywall core note CRUD, local search, or existing local data.
- Show credit cost before expensive cloud actions.
- If credits end/provider fails: app continues in local mode with clear message.
- Keep receipts/ledger for every cloud credit transaction.

## 10. Testing & Quality Gates

- **Unit:** router/parser, schema validation, use cases, credit math, redaction mapping.
- **DB:** migrations, transactions, FTS, outbox idempotency.
- **Widget:** editor, assistant confirmations, settings/privacy toggles.
- **Integration:** offline CRUD, dictate-to-note, cloud opt-in/credit deny (Phase 5), sync conflicts (Phase 6).
- **Perf/safety:** 4 GB Android smoke, no OOM, no sensitive logs.

## 11. Risks & Mitigations

| Risk | Mitigation |
|---|---|
| Model too heavy for budget phones | Device-tier gating, small defaults, on-demand downloads, fallback |
| Speech/LLM runtime integration pain | Interface-first, prototype early, keep text/manual flow solid |
| Provider privacy/retention risk | Server-only calls, PII redaction, DPA/ZDR, on-device-only mode |
| Sync data loss/conflicts | UUIDs, outbox, idempotent ops, revisions/conflict copy |
| Cloud cost abuse | Auth, rate limits, credit reserve, caps, alerts, kill switch |
| Scope creep | Phase gates; no Phase 5+ before MVP exits |

## 12. Build Order for the First Implementation Session

When build starts (after switching out of Plan mode):
1. Copy this roadmap to `F:\Opencode_Project1\local-ai-notes-roadmap.md`.
2. Execute **Phase 0** only.
3. Commit/checkpoint after app shell + tests pass.
4. Execute **Phase 1** and stop for smoke test.
5. Only then start Phase 2.

**Do not start cloud backend, sync, or billing UI before Phase 1/2 are stable.**