"""Credit balances, trial/free grants, and cost rules (roadmap §9).

Free: 100 credits/month. One-time trial: 1,000 credits on first sign-in,
valid 30 days. On-device actions cost 0. Cloud summarize costs 2/5/10 by
text length; a short cloud completion costs 1. All movements are written
to the metadata-only ledger.
"""

from __future__ import annotations

import json
from datetime import datetime, timezone

from sqlalchemy import select
from sqlalchemy.orm import Session

from .models import CreditLedgerEntry, User

FREE_MONTHLY_CREDITS = 100
TRIAL_CREDITS = 1000
TRIAL_DAYS = 30


def summarize_cost(text_length: int) -> int:
    if text_length <= 2000:
        return 2
    if text_length <= 8000:
        return 5
    return 10


def completion_cost(text_length: int) -> int:
    return 1 if text_length <= 4000 else 2


def _month_key(now: datetime) -> str:
    return now.strftime("%Y-%m")


def _apply(db: Session, user: User, delta: int, reason: str, meta: dict) -> None:
    user.balance_credits += delta
    db.add(
        CreditLedgerEntry(
            user_id=user.id,
            delta=delta,
            balance_after=user.balance_credits,
            reason=reason,
            meta=json.dumps(meta),
        )
    )


def grant_trial(db: Session, user: User, now: datetime) -> None:
    _apply(db, user, TRIAL_CREDITS, "trial_grant", {"kind": "trial"})


def ensure_monthly_free_grant(db: Session, user: User, now: datetime) -> None:
    key = _month_key(now)
    if user.last_free_grant_month != key:
        user.last_free_grant_month = key
        _apply(db, user, FREE_MONTHLY_CREDITS, "free_monthly_grant", {"kind": "free"})


def trial_status(user: User, now: datetime) -> dict:
    started = user.trial_started_at
    if started.tzinfo is None:
        started = started.replace(tzinfo=timezone.utc)
    ends = started.timestamp() + TRIAL_DAYS * 86400
    remaining_days = max(0, int((ends - now.timestamp()) // 86400))
    return {
        "active": now.timestamp() < ends,
        "days_remaining": remaining_days,
    }


def charge(
    db: Session, user: User, cost: int, reason: str, meta: dict
) -> bool:
    """Deduct [cost] if affordable. Returns False without deducting."""
    if user.balance_credits < cost:
        return False
    _apply(db, user, -cost, reason, meta)
    return True


def grant_admin(db: Session, user: User, credits: int, reason_note: str) -> None:
    _apply(db, user, credits, "admin_grant", {"kind": "admin", "note": reason_note[:80]})


def recent_ledger(db: Session, user_id: str, limit: int = 50) -> list[CreditLedgerEntry]:
    stmt = (
        select(CreditLedgerEntry)
        .where(CreditLedgerEntry.user_id == user_id)
        .order_by(CreditLedgerEntry.created_at.desc())
        .limit(limit)
    )
    return list(db.scalars(stmt))
