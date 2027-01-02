"""OTP mail delivery.

Production sends real email via SMTP. In dev (no SMTP_HOST) a console
mailer logs the code so a local gateway can be exercised end-to-end —
dev only, never used when APP_ENV=prod (config validation refuses prod
without SMTP).
"""

from __future__ import annotations

import logging
import smtplib
from email.message import EmailMessage

logger = logging.getLogger("gateway.mailer")


class MailNotConfigured(Exception):
    pass


class ConsoleMailer:
    """Dev-only mailer: logs the OTP so local sign-in is testable."""

    def __init__(self) -> None:
        self.sent: list[tuple[str, str]] = []

    async def send_otp(self, email: str, code: str) -> None:
        self.sent.append((email, code))
        logger.warning("DEV OTP for %s: %s", email, code)


class SmtpMailer:
    def __init__(self, settings) -> None:
        self._settings = settings

    async def send_otp(self, email: str, code: str) -> None:
        settings = self._settings
        message = EmailMessage()
        message["Subject"] = "Your Local AI Notes sign-in code"
        message["From"] = settings.smtp_from
        message["To"] = email
        message.set_content(
            f"Your Local AI Notes sign-in code is {code}.\n"
            f"It expires in {settings.otp_ttl_minutes} minutes. "
            "If you did not request it, ignore this email.\n"
        )
        with smtplib.SMTP(settings.smtp_host, settings.smtp_port, timeout=20) as smtp:
            smtp.starttls()
            if settings.smtp_username:
                smtp.login(settings.smtp_username, settings.smtp_password)
            smtp.send_message(message)


def build_mailer(settings):
    if settings.smtp_configured:
        return SmtpMailer(settings)
    if settings.is_prod:
        raise MailNotConfigured("SMTP_HOST is required in prod")
    return ConsoleMailer()
