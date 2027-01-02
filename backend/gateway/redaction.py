"""PII redaction + short-TTL rehydration.

Personal identifiers (email, Indian PAN/Aadhaar/IFSC, payment cards,
phone numbers) are replaced with typed placeholders such as ``<<EMAIL_1>>``
before text reaches a third-party provider. The mapping lives only in
memory for the duration of one request and is discarded immediately
after the response is rehydrated — it is never persisted or logged.
"""

from __future__ import annotations

import re
import time
from dataclasses import dataclass, field

_EMAIL = re.compile(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}")
_PAN = re.compile(r"\b[A-Za-z]{5}[0-9]{4}[A-Za-z]\b")
_AADHAAR = re.compile(r"\b[2-9][0-9]{3}(?:[ -][0-9]{4}){2}\b|\b[2-9][0-9]{11}\b")
_IFSC = re.compile(r"\b[A-Za-z]{4}0[A-Za-z0-9]{6}\b")
_CARD_CANDIDATE = re.compile(r"\b(?:[0-9][ -]?){12,18}[0-9]\b")
# International (+CC ...) or Indian mobile (starts 6-9, 10 digits, optional
# spaces), with optional separators. Dates/amounts do not match the digit
# counts + start-digit rules here in practice.
_PHONE = re.compile(
    r"(?:\+[1-9][0-9]{0,2}(?:[ -][0-9]{2,5}){1,4}|\b[6-9][0-9]{4}[ -][0-9]{5}\b|\b[6-9][0-9]{9}\b)"
)


def _luhn_ok(digits: str) -> bool:
    total = 0
    alt = False
    for ch in reversed(digits):
        d = int(ch)
        if alt:
            d = d * 2
            if d > 9:
                d -= 9
        total += d
        alt = not alt
    return total % 10 == 0


@dataclass
class RedactionResult:
    text: str
    mapping: dict[str, str] = field(default_factory=dict)
    expires_at: float = 0.0

    def rehydrate(self, text: str) -> str:
        if time.monotonic() > self.expires_at:
            return text
        for placeholder, original in self.mapping.items():
            text = text.replace(placeholder, original)
        return text

    def discard(self) -> None:
        self.mapping.clear()


class Redactor:
    """Stateful per-request redactor; create one per AI request."""

    def __init__(self, ttl_seconds: float = 120.0) -> None:
        self._ttl = ttl_seconds
        self._counters: dict[str, int] = {}
        self._seen: dict[tuple[str, str], str] = {}
        self._mapping: dict[str, str] = {}

    def _placeholder(self, kind: str, value: str) -> str:
        key = (kind, value)
        if key in self._seen:
            return self._seen[key]
        self._counters[kind] = self._counters.get(kind, 0) + 1
        placeholder = f"<<{kind}_{self._counters[kind]}>>"
        self._seen[key] = placeholder
        self._mapping[placeholder] = value
        return placeholder

    def redact(self, text: str) -> RedactionResult:
        def sub(kind: str):
            return lambda m: self._placeholder(kind, m.group(0))

        out = _EMAIL.sub(sub("EMAIL"), text)
        out = _PAN.sub(sub("PAN"), out)

        def card_sub(m: re.Match) -> str:
            digits = re.sub(r"[^0-9]", "", m.group(0))
            if 13 <= len(digits) <= 19 and _luhn_ok(digits):
                return self._placeholder("CARD", m.group(0))
            return m.group(0)

        # Cards before Aadhaar: a 16-digit card starts with 12 digits that
        # would otherwise be eaten as an Aadhaar. The Luhn guard keeps
        # this ordering safe for genuine Aadhaar numbers.
        out = _CARD_CANDIDATE.sub(card_sub, out)
        out = _AADHAAR.sub(sub("AADHAAR"), out)
        out = _IFSC.sub(sub("IFSC"), out)
        out = _PHONE.sub(sub("PHONE"), out)
        return RedactionResult(
            text=out,
            mapping=dict(self._mapping),
            expires_at=time.monotonic() + self._ttl,
        )
