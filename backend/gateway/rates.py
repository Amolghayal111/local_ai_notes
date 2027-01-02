"""Sliding-window rate limiting.

Default is an in-process limiter (right-sized for a single-instance dev
deployment). With REDIS_URL set, limits use Redis INCR+EXPIRE counters
so multi-instance deployments share them; any Redis failure falls back
to the in-process limiter rather than failing requests open/closed
silently — the fallback is logged by the caller at startup only.
"""

from __future__ import annotations

import time
from collections import deque


class RateLimiter:
    def __init__(self, redis_url: str = "") -> None:
        self._redis = None
        if redis_url:
            try:  # pragma: no cover - exercised only with a real Redis
                import redis as redis_lib

                self._redis = redis_lib.Redis.from_url(redis_url)
                self._redis.ping()
            except Exception:  # noqa: BLE001
                self._redis = None
        self._hits: dict[str, deque[float]] = {}

    def allow(self, key: str, limit: int, window_seconds: int) -> bool:
        if self._redis is not None:  # pragma: no cover - needs live Redis
            try:
                bucket = f"rl:{key}"
                count = int(self._redis.incr(bucket))
                if count == 1:
                    self._redis.expire(bucket, window_seconds)
                return count <= limit
            except Exception:  # noqa: BLE001 - fall through to memory
                pass
        now = time.monotonic()
        hits = self._hits.setdefault(key, deque())
        cutoff = now - window_seconds
        while hits and hits[0] <= cutoff:
            hits.popleft()
        if len(hits) >= limit:
            return False
        hits.append(now)
        return True
