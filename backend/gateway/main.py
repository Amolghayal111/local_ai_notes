"""Phase 5 Cloud AI Gateway API.

Endpoints (all JSON, all metadata-only logging):
  GET  /health
  POST /v1/auth/otp/request    {email} -> OTP issued (rate-limited)
  POST /v1/auth/otp/verify     {email, code} -> tokens + account
  POST /v1/auth/refresh        {refresh_token} -> rotated tokens
  POST /v1/auth/logout         {refresh_token} -> 204
  GET  /v1/me                  -> account + credits + consent
  PUT  /v1/me/consent          {granted} -> account
  GET  /v1/usage               -> balance + recent ledger (no content)
  POST /v1/ai/summarize        {text, title?}  (auth + consent + credits)
  POST /v1/ai/complete         {text}          (auth + consent + credits)
  POST /v1/admin/credits/grant {email, credits, reason} (admin key)

AI calls redact PII before the provider sees text, rehydrate the reply,
charge credits only on provider success, and never persist or log the
text, prompt, or result.
"""

from __future__ import annotations

import hashlib
import logging
import uuid
from datetime import datetime, timedelta, timezone

from fastapi import Depends, FastAPI, Header, HTTPException, Request
from fastapi.responses import JSONResponse
from pydantic import BaseModel, Field
from sqlalchemy import create_engine, select
from sqlalchemy.orm import Session, sessionmaker

from . import credits
from .config import Settings, load_settings
from .mailer import build_mailer
from .models import Base, CreditLedgerEntry, OtpChallenge, RefreshToken, User
from .providers import ProviderError, build_provider
from .rates import RateLimiter
from .redaction import Redactor
from .security import (
    TokenError,
    hash_secret,
    new_otp_code,
    new_refresh_token,
    normalize_email,
    sign_access_token,
    verify_access_token,
)

logger = logging.getLogger("gateway")
MAX_AI_TEXT_CHARS = 20000
AI_RATE_LIMIT = 30  # per user per minute
OTP_RATE_LIMIT = 5  # per email per 10 minutes
OTP_IP_RATE_LIMIT = 20


def _now() -> datetime:
    return datetime.now(timezone.utc)


def _aware(value: datetime) -> datetime:
    return value if value.tzinfo else value.replace(tzinfo=timezone.utc)


class OtpRequestBody(BaseModel):
    email: str = Field(min_length=3, max_length=320)


class OtpVerifyBody(BaseModel):
    email: str = Field(min_length=3, max_length=320)
    code: str = Field(min_length=6, max_length=6)


class RefreshBody(BaseModel):
    refresh_token: str


class ConsentBody(BaseModel):
    granted: bool


class TextBody(BaseModel):
    text: str = Field(min_length=1, max_length=MAX_AI_TEXT_CHARS)
    title: str | None = Field(default=None, max_length=200)


class GrantBody(BaseModel):
    email: str = Field(min_length=3, max_length=320)
    credits: int = Field(ge=1, le=1_000_000)
    reason: str = Field(default="admin grant", max_length=80)


def _account_view(user: User, now: datetime) -> dict:
    trial = credits.trial_status(user, now)
    return {
        "email": user.email,
        "plan": user.plan,
        "balance_credits": user.balance_credits,
        "trial_active": trial["active"],
        "trial_days_remaining": trial["days_remaining"],
        "cloud_consent_granted": bool(user.cloud_consent_granted),
    }


def create_app(
    settings: Settings | None = None,
    *,
    mailer=None,
    provider=None,
    limiter: RateLimiter | None = None,
) -> FastAPI:
    settings = settings or load_settings()
    settings.validate_for_prod()
    engine_kwargs = {}
    if settings.database_url.startswith("sqlite"):
        engine_kwargs["connect_args"] = {"check_same_thread": False}
    engine = create_engine(settings.database_url, **engine_kwargs)
    Base.metadata.create_all(engine)
    session_factory = sessionmaker(bind=engine, expire_on_commit=False)
    mailer = mailer or build_mailer(settings)
    provider = provider or build_provider(settings)
    limiter = limiter or RateLimiter(settings.redis_url)
    app = FastAPI(title="Local AI Notes Gateway", version="1.0.0")
    app.state.settings = settings
    app.state.provider = provider
    app.state.mailer = mailer
    app.state.limiter = limiter
    app.state.session_factory = session_factory

    def db_session():
        session = session_factory()
        try:
            yield session
        finally:
            session.close()

    def get_current_user(
        authorization: str | None = Header(default=None),
        db: Session = Depends(db_session),
    ) -> User:
        if not authorization or not authorization.startswith("Bearer "):
            raise HTTPException(status_code=401, detail="missing bearer token")
        try:
            payload = verify_access_token(
                settings.jwt_secret, authorization.removeprefix("Bearer ")
            )
        except TokenError as exc:
            raise HTTPException(status_code=401, detail=str(exc)) from exc
        user = db.get(User, payload["sub"])
        if user is None:
            raise HTTPException(status_code=401, detail="unknown user")
        # Lazy monthly free grant keeps balances current on any authed call.
        before = user.balance_credits
        credits.ensure_monthly_free_grant(db, user, _now())
        if user.balance_credits != before:
            db.commit()
        return user

    def issue_tokens(db: Session, user: User, family_id: str | None = None) -> dict:
        family_id = family_id or str(uuid.uuid4())
        raw_refresh = new_refresh_token()
        db.add(
            RefreshToken(
                user_id=user.id,
                family_id=family_id,
                token_hash=hash_secret(settings.jwt_secret, raw_refresh),
                expires_at=_now() + timedelta(days=settings.refresh_token_ttl_days),
            )
        )
        db.commit()
        return {
            "access_token": sign_access_token(
                settings.jwt_secret,
                user.id,
                user.email,
                settings.access_token_ttl_minutes,
            ),
            "refresh_token": raw_refresh,
            "token_type": "bearer",
            "account": _account_view(user, _now()),
        }

    @app.get("/health")
    def health() -> dict:
        return {"status": "ok", "provider": provider.name}

    @app.post("/v1/auth/otp/request")
    async def otp_request(body: OtpRequestBody, request: Request, db: Session = Depends(db_session)):
        email = normalize_email(body.email)
        if "@" not in email or "." not in email.rsplit("@", 1)[-1]:
            raise HTTPException(status_code=400, detail="invalid email")
        client_ip = request.client.host if request.client else "unknown"
        if not limiter.allow(f"otp-email:{email}", OTP_RATE_LIMIT, 600):
            raise HTTPException(status_code=429, detail="too many code requests")
        if not limiter.allow(f"otp-ip:{client_ip}", OTP_IP_RATE_LIMIT, 600):
            raise HTTPException(status_code=429, detail="too many code requests")
        code = new_otp_code()
        db.add(
            OtpChallenge(
                email=email,
                code_hmac=hash_secret(settings.jwt_secret, f"{email}:{code}"),
                expires_at=_now() + timedelta(minutes=settings.otp_ttl_minutes),
            )
        )
        db.commit()
        try:
            await mailer.send_otp(email, code)
        except Exception as exc:  # noqa: BLE001 - delivery failure only
            logger.warning("otp delivery failed (%s)", type(exc).__name__)
            raise HTTPException(status_code=502, detail="could not send code") from exc
        return {"sent": True, "expires_in_minutes": settings.otp_ttl_minutes}

    @app.post("/v1/auth/otp/verify")
    def otp_verify(body: OtpVerifyBody, db: Session = Depends(db_session)):
        email = normalize_email(body.email)
        stmt = (
            select(OtpChallenge)
            .where(
                OtpChallenge.email == email,
                OtpChallenge.consumed_at.is_(None),
            )
            .order_by(OtpChallenge.created_at.desc())
        )
        challenge = db.scalars(stmt).first()
        now = _now()
        if challenge is None or _aware(challenge.expires_at) < now:
            raise HTTPException(status_code=400, detail="code expired or not requested")
        if challenge.attempts >= 5:
            raise HTTPException(status_code=400, detail="too many attempts; request a new code")
        expected = hash_secret(settings.jwt_secret, f"{email}:{body.code}")
        if not _hmac_equal(expected, challenge.code_hmac):
            challenge.attempts += 1
            db.commit()
            raise HTTPException(status_code=400, detail="incorrect code")
        challenge.consumed_at = now
        challenge.attempts += 1
        user = db.scalars(select(User).where(User.email == email)).first()
        if user is None:
            user = User(email=email, trial_started_at=now)
            db.add(user)
            db.flush()
            credits.grant_trial(db, user, now)
            credits.ensure_monthly_free_grant(db, user, now)
        db.commit()
        logger.info("auth.otp_verified")
        return issue_tokens(db, user)

    @app.post("/v1/auth/refresh")
    def refresh(body: RefreshBody, db: Session = Depends(db_session)):
        token_hash = hash_secret(settings.jwt_secret, body.refresh_token)
        row = db.scalars(
            select(RefreshToken).where(RefreshToken.token_hash == token_hash)
        ).first()
        if row is None:
            raise HTTPException(status_code=401, detail="invalid refresh token")
        if row.revoked_at is not None:
            # Reuse of a rotated token: revoke the whole family.
            family = db.scalars(
                select(RefreshToken).where(RefreshToken.family_id == row.family_id)
            )
            for entry in family:
                entry.revoked_at = _now()
            db.commit()
            raise HTTPException(status_code=401, detail="refresh token reuse detected")
        if _aware(row.expires_at) < _now():
            raise HTTPException(status_code=401, detail="refresh token expired")
        user = db.get(User, row.user_id)
        if user is None:
            raise HTTPException(status_code=401, detail="unknown user")
        row.revoked_at = _now()
        db.commit()
        return issue_tokens(db, user, family_id=row.family_id)

    @app.post("/v1/auth/logout")
    def logout(body: RefreshBody, db: Session = Depends(db_session)):
        token_hash = hash_secret(settings.jwt_secret, body.refresh_token)
        row = db.scalars(
            select(RefreshToken).where(RefreshToken.token_hash == token_hash)
        ).first()
        if row is not None:
            row.revoked_at = _now()
            db.commit()
        return JSONResponse(status_code=204, content=None)

    @app.get("/v1/me")
    def me(user: User = Depends(get_current_user)):
        return _account_view(user, _now())

    @app.put("/v1/me/consent")
    def set_consent(
        body: ConsentBody,
        user: User = Depends(get_current_user),
        db: Session = Depends(db_session),
    ):
        user.cloud_consent_granted = body.granted
        user.cloud_consent_at = _now() if body.granted else None
        db.commit()
        logger.info("consent.cloud_changed granted=%s", body.granted)
        return _account_view(user, _now())

    @app.get("/v1/usage")
    def usage(user: User = Depends(get_current_user), db: Session = Depends(db_session)):
        entries = credits.recent_ledger(db, user.id)
        return {
            "account": _account_view(user, _now()),
            "entries": [
                {
                    "delta": e.delta,
                    "balance_after": e.balance_after,
                    "reason": e.reason,
                    "created_at": _aware(e.created_at).isoformat(),
                }
                for e in entries
            ],
        }

    async def run_ai(
        *,
        user: User,
        db: Session,
        kind: str,
        text: str,
        title: str | None,
    ) -> dict:
        cost = (
            credits.summarize_cost(len(text))
            if kind == "summarize"
            else credits.completion_cost(len(text))
        )
        if not user.cloud_consent_granted:
            raise HTTPException(status_code=403, detail="cloud consent required")
        if not limiter.allow(f"ai:{user.id}", AI_RATE_LIMIT, 60):
            raise HTTPException(status_code=429, detail="rate limit exceeded")
        if user.balance_credits < cost:
            raise HTTPException(status_code=402, detail="insufficient credits")

        redactor = Redactor()
        redacted = redactor.redact(text)
        redacted_title = redactor.redact(title).text if title else ""
        system_prompt = (
            "You summarize notes in one short paragraph. "
            "Placeholders like <<EMAIL_1>> stand for private details; "
            "keep them unchanged in your reply."
            if kind == "summarize"
            else "You are a helpful notes assistant. Keep placeholders unchanged."
        )
        user_text = f"{redacted_title}\n\n{redacted.text}".strip() if kind == "summarize" else redacted.text
        try:
            raw_result = await provider.complete(system_prompt, user_text.strip())
        except ProviderError as exc:
            redacted.discard()
            raise HTTPException(status_code=502, detail="provider unavailable") from exc
        result_text = redacted.rehydrate(raw_result)
        redacted.discard()
        if not result_text.strip():
            raise HTTPException(status_code=502, detail="empty provider result")
        # Charge only on success; re-check balance inside this transaction.
        db.refresh(user)
        if not credits.charge(db, user, cost, f"ai_{kind}", {"kind": kind}):
            db.rollback()
            raise HTTPException(status_code=402, detail="insufficient credits")
        db.commit()
        logger.info("ai.%s_ok cost=%s balance=%s", kind, cost, user.balance_credits)
        return {
            "text": result_text,
            "credits_charged": cost,
            "balance_credits": user.balance_credits,
            "provider": provider.name,
        }

    @app.post("/v1/ai/summarize")
    async def ai_summarize(
        body: TextBody,
        user: User = Depends(get_current_user),
        db: Session = Depends(db_session),
    ):
        return await run_ai(user=user, db=db, kind="summarize", text=body.text, title=body.title)

    @app.post("/v1/ai/complete")
    async def ai_complete(
        body: TextBody,
        user: User = Depends(get_current_user),
        db: Session = Depends(db_session),
    ):
        return await run_ai(user=user, db=db, kind="complete", text=body.text, title=None)

    @app.post("/v1/admin/credits/grant")
    def admin_grant(
        body: GrantBody,
        x_admin_key: str | None = Header(default=None),
        db: Session = Depends(db_session),
    ):
        if not settings.admin_api_key or not _hmac_equal(
            x_admin_key or "", settings.admin_api_key
        ):
            raise HTTPException(status_code=403, detail="admin key required")
        email = normalize_email(body.email)
        user = db.scalars(select(User).where(User.email == email)).first()
        if user is None:
            raise HTTPException(status_code=404, detail="unknown user")
        credits.grant_admin(db, user, body.credits, body.reason)
        db.commit()
        return {"email": email, "balance_credits": user.balance_credits}

    return app


def _hmac_equal(a: str, b: str) -> bool:
    import hmac as _hmac

    return _hmac.compare_digest(a.encode(), b.encode())


# ASGI entrypoint for `uvicorn gateway.main:app`. Eager by design: uvicorn
# reads the module attribute directly, so a lazy/None placeholder breaks
# server startup even though create_app() itself works.
app = create_app()
