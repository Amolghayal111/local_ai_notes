# Local AI Notes — Cloud Gateway (Phase 5)

FastAPI backend for the optional opt-in cloud AI features. The Flutter app
never talks to an AI provider directly: provider keys exist only here.

## What it does

- **Email OTP auth** — 6-digit codes (HMAC-hashed at rest, 10-minute TTL,
  attempt-limited), short-lived JWT access tokens, rotating refresh tokens
  with reuse detection. No passwords stored.
- **Credits** — free plan gets 100 credits/month; first sign-in grants a
  one-time 1,000-credit / 30-day trial. Cloud summaries cost 2/5/10 credits
  by length, short completions 1–2. Failed provider calls charge nothing.
  Every movement is a metadata-only ledger row (reason + amounts). No
  payments yet — top-ups are granted via the admin endpoint.
- **Rate limits** — per-email/IP OTP limits and per-user AI limits,
  in-process by default, shared via Redis when `REDIS_URL` is set.
- **PII redaction + rehydrate** — emails, phone numbers, PAN, Aadhaar,
  IFSC codes, and Luhn-valid card numbers are replaced with placeholders
  (`<<EMAIL_1>>`, …) before text reaches the provider. The mapping lives
  only in memory for one request and is discarded after the reply is
  rehydrated. Note text, prompts, and results are never persisted or
  logged — logs carry only event names and counts.
- **Provider routing** — `PROVIDER_MODE=openai` talks to any
  OpenAI-compatible `/chat/completions` endpoint (DeepSeek by default via
  `PROVIDER_BASE_URL`/`PROVIDER_MODEL`). `PROVIDER_MODE=mock` (dev/test)
  returns a deterministic echo so the whole flow runs with no key.

## API

| Endpoint | Purpose |
|---|---|
| `GET /health` | Liveness + active provider name |
| `POST /v1/auth/otp/request` | Email a sign-in code |
| `POST /v1/auth/otp/verify` | Code → tokens + account (first sign-in grants trial) |
| `POST /v1/auth/refresh` | Rotate refresh token |
| `POST /v1/auth/logout` | Revoke refresh token |
| `GET /v1/me` | Account, balance, trial, consent |
| `PUT /v1/me/consent` | Grant/withdraw cloud consent |
| `GET /v1/usage` | Balance + recent ledger (metadata only) |
| `POST /v1/ai/summarize` | Summarize selected text (auth + consent + credits) |
| `POST /v1/ai/complete` | Short completion (auth + consent + credits) |
| `POST /v1/admin/credits/grant` | Grant credits (`X-Admin-Key` header) |

## Run locally (dev)

```powershell
cd backend
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements-dev.txt
$env:APP_ENV='dev'; $env:PROVIDER_MODE='mock'
.\.venv\Scripts\python.exe -m uvicorn gateway.main:app --port 8000
```

In dev (no `SMTP_HOST`) the OTP code is printed to the server log by the
console mailer so local sign-in is testable. Production refuses to start
without `JWT_SECRET` and SMTP configured.

Client build flags to point the app at it:

```powershell
flutter run --dart-define=FEATURE_CLOUD_AI=true --dart-define=CLOUD_GATEWAY_URL=http://10.0.2.2:8000
# (10.0.2.2 = host machine from the Android emulator; use your LAN IP / HTTPS URL on a real phone)
```

## Run with Docker (prod shape)

```powershell
# set PROVIDER_API_KEY + SMTP_* in your environment first
docker compose up --build
```

`docker-compose.yml` wires Postgres + the gateway (`REDIS_URL` points at
the optional `redis` profile — enable with `--profile redis`).

## Tests

```powershell
.\.venv\Scripts\python.exe -m pytest tests -q
```

## Operator notes

- Set a long random `JWT_SECRET`, a real `DATABASE_URL` (Postgres in prod,
  SQLite only for dev), `ADMIN_API_KEY`, SMTP credentials, and the provider
  key in the hosting environment — never commit secrets (`.env` is ignored;
  `.env.example` lists every variable).
- Before production use: put the gateway behind HTTPS (TLS), decide on a
  data-processing agreement / zero-retention terms with the provider, and
  publish the app privacy policy (Phase 7).
