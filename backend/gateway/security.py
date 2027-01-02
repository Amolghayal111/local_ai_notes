"""JWT (HS256, stdlib) + OTP/token hashing helpers.

Only hashes of OTP codes and refresh tokens are ever stored. Access
tokens are short-lived signed JWTs carrying just the user id + email.
"""

from __future__ import annotations

import base64
import hashlib
import hmac
import json
import secrets
import time


def _b64encode(raw: bytes) -> str:
    return base64.urlsafe_b64encode(raw).rstrip(b"=").decode("ascii")


def _b64decode(text: str) -> bytes:
    return base64.urlsafe_b64decode(text + "=" * (-len(text) % 4))


class TokenError(Exception):
    pass


def sign_access_token(
    secret: str, user_id: str, email: str, ttl_minutes: int
) -> str:
    header = _b64encode(
        json.dumps({"alg": "HS256", "typ": "JWT"}, separators=(",", ":")).encode()
    )
    payload = _b64encode(
        json.dumps(
            {
                "sub": user_id,
                "email": email,
                "type": "access",
                "exp": int(time.time()) + ttl_minutes * 60,
            },
            separators=(",", ":"),
        ).encode()
    )
    signing_input = f"{header}.{payload}"
    signature = hmac.new(
        secret.encode(), signing_input.encode(), hashlib.sha256
    ).digest()
    return f"{signing_input}.{_b64encode(signature)}"


def verify_access_token(secret: str, token: str) -> dict:
    parts = token.split(".")
    if len(parts) != 3:
        raise TokenError("malformed token")
    header_b64, payload_b64, signature_b64 = parts
    expected = hmac.new(
        secret.encode(), f"{header_b64}.{payload_b64}".encode(), hashlib.sha256
    ).digest()
    try:
        given = _b64decode(signature_b64)
        payload_raw = _b64decode(payload_b64)
        header = json.loads(_b64decode(header_b64))
    except Exception as exc:  # noqa: BLE001 - any decode failure = bad token
        raise TokenError("malformed token") from exc
    if header.get("alg") != "HS256":
        raise TokenError("unexpected alg")
    if not hmac.compare_digest(expected, given):
        raise TokenError("bad signature")
    payload = json.loads(payload_raw)
    if payload.get("type") != "access":
        raise TokenError("wrong token type")
    if int(payload.get("exp", 0)) < int(time.time()):
        raise TokenError("token expired")
    return payload


def new_otp_code() -> str:
    return f"{secrets.randbelow(1_000_000):06d}"


def hash_secret(secret: str, value: str) -> str:
    return hmac.new(secret.encode(), value.encode(), hashlib.sha256).hexdigest()


def new_refresh_token() -> str:
    return secrets.token_urlsafe(32)


def normalize_email(email: str) -> str:
    return email.strip().lower()
