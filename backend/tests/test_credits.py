from datetime import datetime, timezone

from gateway import credits
from gateway.models import User


def test_cost_tables():
    assert credits.summarize_cost(10) == 2
    assert credits.summarize_cost(2000) == 2
    assert credits.summarize_cost(2001) == 5
    assert credits.summarize_cost(8001) == 10
    assert credits.completion_cost(10) == 1
    assert credits.completion_cost(4001) == 2


def test_trial_status_expires_after_30_days():
    user = User(trial_started_at=datetime(2027, 1, 1, tzinfo=timezone.utc))
    assert credits.trial_status(user, datetime(2027, 1, 15, tzinfo=timezone.utc))["active"]
    assert not credits.trial_status(
        user, datetime(2027, 2, 15, tzinfo=timezone.utc)
    )["active"]
