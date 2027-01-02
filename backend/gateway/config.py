"""Gateway configuration from environment variables.

The app never talks to an AI provider directly: provider keys exist only
here, on the server. Local development defaults to SQLite + the mock
provider + a console mailer; production must set real secrets.
"""

from __future__ import annotations

import os
from dataclasses import dataclass


@dataclass(frozen=True)
class Settings:
    app_env: str = "dev"
    database_url: str = "sqlite:///./local_ai_notes_gateway.db"
    jwt_secret: str = "dev-only-change-me-in-production"
    access_token_ttl_minutes: int = 15
    refresh_token_ttl_days: int = 30
    otp_ttl_minutes: int = 10
    # Provider routing: "auto" uses the OpenAI-compatible adapter when a
    # base URL + key are configured, otherwise the deterministic mock
    # (dev/test only; refused in prod by create_app checks via mode).
    provider_mode: str = "auto"
    provider_base_url: str = ""
    provider_api_key: str = ""
    provider_model: str = "deepseek-chat"
    admin_api_key: str = ""
    smtp_host: str = ""
    smtp_port: int = 587
    smtp_username: str = ""
    smtp_password: str = ""
    smtp_from: str = "Local AI Notes <no-reply@localhost>"
    redis_url: str = ""

    @property
    def is_prod(self) -> bool:
        return self.app_env == "prod"

    @property
    def smtp_configured(self) -> bool:
        return bool(self.smtp_host)

    def validate_for_prod(self) -> None:
        if not self.is_prod:
            return
        problems = []
        if self.jwt_secret == "dev-only-change-me-in-production":
            problems.append("JWT_SECRET must be set in prod")
        if not self.smtp_configured:
            problems.append("SMTP_HOST must be set in prod (OTP delivery)")
        if problems:
            raise RuntimeError("Invalid prod config: " + "; ".join(problems))


def load_settings(**overrides) -> Settings:
    base = Settings(
        app_env=os.getenv("APP_ENV", "dev"),
        database_url=os.getenv(
            "DATABASE_URL", "sqlite:///./local_ai_notes_gateway.db"
        ),
        jwt_secret=os.getenv("JWT_SECRET", "dev-only-change-me-in-production"),
        provider_mode=os.getenv("PROVIDER_MODE", "auto"),
        provider_base_url=os.getenv("PROVIDER_BASE_URL", "").rstrip("/"),
        provider_api_key=os.getenv("PROVIDER_API_KEY", ""),
        provider_model=os.getenv("PROVIDER_MODEL", "deepseek-chat"),
        admin_api_key=os.getenv("ADMIN_API_KEY", ""),
        smtp_host=os.getenv("SMTP_HOST", ""),
        smtp_port=int(os.getenv("SMTP_PORT", "587")),
        smtp_username=os.getenv("SMTP_USERNAME", ""),
        smtp_password=os.getenv("SMTP_PASSWORD", ""),
        smtp_from=os.getenv(
            "SMTP_FROM", "Local AI Notes <no-reply@localhost>"
        ),
        redis_url=os.getenv("REDIS_URL", ""),
    )
    return Settings(**{**base.__dict__, **overrides})
