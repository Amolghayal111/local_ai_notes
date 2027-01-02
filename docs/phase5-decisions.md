# Phase 5 Decisions — Cloud AI Gateway (V1)

Date: 2027-01-02. Scope: FastAPI gateway (auth, rate limits, credits,
provider routing), PII redaction + short-TTL rehydrate, consent UI, credit
ledger, trial, usage screen, and the client integration behind
`FEATURE_CLOUD_AI`. Sync (Phase 6) is unchanged and stays off; payments are
deferred (see §5).

Owner decisions taken at phase start: **email OTP auth**, **generic
OpenAI-compatible provider adapter**, **trial + free quota with no payments
in this cut**, backend in `AI_Notes1/backend/` with the client flag **default
off** (and additionally requiring a configured gateway URL).

## 1. What shipped

### Backend (`backend/`, FastAPI + SQLAlchemy)

- **Auth:** email OTP (6 digits, HMAC-hashed at rest, 10-min TTL, 5-attempt
  cap, per-email + per-IP rate limits). Access tokens are short-lived
  HS256 JWTs (stdlib-signed, no extra dependency); refresh tokens are
  opaque, hashed at rest, rotated on every use, with whole-family
  revocation on reuse. No passwords anywhere.
- **Credits:** free plan 100 credits/month (lazy monthly grant on any
  authed call); first sign-in grants a one-time 1,000-credit, 30-day trial.
  Costs: summarize 2/5/10 by text length (≤2000 / ≤8000 / more chars),
  completion 1/2. Credits are charged **only after provider success**;
  failures and insufficient balance deduct nothing. Every movement is a
  `credit_ledger` row (delta, balance_after, reason, small JSON meta) —
  never content.
- **Redaction:** emails, phones (intl + Indian mobile), PAN, Aadhaar,
  IFSC, and Luhn-valid cards become `<<TYPE_n>>` placeholders before the
  provider call. Cards are checked before Aadhaar (a 16-digit card starts
  with 12 digits that would otherwise be eaten as Aadhaar; the Luhn guard
  makes the ordering safe). The mapping is in-memory per request and
  discarded after rehydration (TTL 120 s).
- **Provider routing:** `PROVIDER_MODE=openai|mock|auto`. The OpenAI-
  compatible adapter posts to `{PROVIDER_BASE_URL}/chat/completions`
  (DeepSeek default model `deepseek-chat`); keys live only in server env.
  `mock` is a deterministic echo used by tests/dev, which also proves
  redaction (the provider only ever sees placeholders).
- **Rate limits:** sliding-window per-email/IP (OTP) and per-user (AI,
  30/min); in-process by default, Redis counters when `REDIS_URL` is set.
- **Admin:** `POST /v1/admin/credits/grant` behind `X-Admin-Key` — the
  no-payments top-up path for now.
- **Storage:** Postgres via `DATABASE_URL` in prod (`psycopg` v3), SQLite
  file in dev. Only account/credit metadata is ever stored.
- **Deployment:** `Dockerfile` + `docker-compose.yml` (Postgres, optional
  Redis profile). Prod startup refuses missing `JWT_SECRET`/SMTP.

### Client (`app/lib/features/cloud/`)

- **Gating, belt and braces:** `FEATURE_CLOUD_AI` (default **false**, build
  opt-in) **and** `CLOUD_GATEWAY_URL` must both be set, or the client is
  never constructed. Even then, nothing is sent unless the user is signed
  in **and** has granted cloud consent (server-enforced too: the gateway
  returns 403 without consent).
- **Auth/session:** OTP request/verify in Settings → Cloud AI
  (`/settings/cloud`, tile in the AI & voice card when the flag is on).
  Session (tokens + account snapshot) persists in `flutter_secure_storage`;
  the Cloud page shows balance/plan/trial, the consent switch (withdrawal
  is one tap, same control), and the metadata-only usage ledger.
- **Assistant step 4:** router order is now rules → FAQ → on-device model →
  **cloud summarizer** → extractive fallback. The cloud step only fires for
  note summaries, only with consent, sends only that note's title+body,
  and any failure falls back silently. Implemented behind the existing
  `CloudNoteSummarizer` port; no provider is ever called from the app.
- **Local DB v2:** new metadata-only `usage_ledger` table (reason, credit
  delta, balance after, timestamp) created via a v1→v2 migration;
  `Delete all local data` clears it too. It records amounts only — never
  note text or results.
- **Logging:** `cloud.*` events carry only `status`/`mode` (error kind,
  sent/failed, on/off). Emails, note text, tokens, prompts, and results
  are never logged on either side.

## 2. Privacy posture

- Audio never goes anywhere near the gateway (there is no audio endpoint).
- Only user-selected text is sent, per explicit send, after consent;
  redaction happens before the provider, rehydration after, and the
  mapping is discarded within the request.
- Server logs record event names and credit counts only; the database
  stores no note content, prompts, or model output.
- On-device-only mode remains the default and fully functional with the
  flag off, the URL unset, consent off, or the gateway unreachable.

## 3. Verification

- **Backend:** 13 pytest tests pass (redaction units incl. card/Aadhaar
  ordering and Luhn guard; OTP sign-in grants trial+free = 1100; consent
  gate 403; summarize charges 2 and reveals redaction→rehydration through
  the mock provider; refresh rotation + reuse revokes the family; admin
  grant needs the key; provider failure charges 0). Live uvicorn smoke:
  OTP request → console-mailer code → verify (1100) → consent → summarize
  (charged 2, balance 1098, email/PAN restored only in the reply).
- **Client:** 264 `flutter test` pass (23 new: wire models, controller
  sign-in/consent/sign-out/restore, HTTP client status→error mapping via
  `MockClient`, assistant cloud-step routing + consent gate in
  `GatewayCloudSummarizer`, Cloud page widget flows for flag-off /
  unconfigured / OTP / consent on-off). `flutter analyze` clean; debug APK
  builds. Schema-v2 test updated (user_version 2 + `usage_ledger`).
- **Found by the live smoke:** the ASGI entrypoint was a lazy `None`
  placeholder that uvicorn cannot call — fixed to eager `create_app()`
  (unit tests used the factory, so they never saw it).

## 4. Not verified / limits

- No real provider key was exercised (owner supplies
  `PROVIDER_API_KEY`); DeepSeek/OpenAI-compatible request/response shapes
  are covered against the documented API plus the mock.
- No production hosting yet (no domain/TLS/SMTP/provider account) — local
  dev and Docker shapes only. iOS still unverified (no macOS/Xcode).
- Compose Postgres/Redis path is config-checked but was not booted here
  (SQLite dev path is the tested one).
- Cloud *chat* completions (`/v1/ai/complete`) exist server-side and in the
  client interface, but the assistant only wires cloud summaries in this
  cut; conversational cloud replies are a follow-up.

## 5. Deferred (explicitly not in this cut)

- **Payments:** Razorpay/subscriptions/Play billing — credits are granted
  via trial, monthly free quota, and the admin endpoint until then.
- **Sync (Phase 6)**, multi-device sessions UI, account deletion/export
  endpoints (Phase 7 privacy flows).
- **Provider DPA/ZDR verification** and breach runbook (§8 of the roadmap)
  before any production traffic with real user text.
