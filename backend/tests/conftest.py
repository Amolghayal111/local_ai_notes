import pytest
from fastapi.testclient import TestClient

from gateway.config import Settings
from gateway.mailer import ConsoleMailer
from gateway.main import create_app
from gateway.providers import MockProvider


@pytest.fixture()
def harness(tmp_path):
    settings = Settings(
        app_env="dev",
        database_url=f"sqlite:///{tmp_path}/test.db",
        jwt_secret="test-secret",
        provider_mode="mock",
        admin_api_key="admin-test-key",
    )
    mailer = ConsoleMailer()
    provider = MockProvider()
    app = create_app(settings, mailer=mailer, provider=provider)
    client = TestClient(app)
    return {"client": client, "mailer": mailer, "provider": provider, "settings": settings}


def sign_in(harness, email="user@example.com"):
    client = harness["client"]
    r = client.post("/v1/auth/otp/request", json={"email": email})
    assert r.status_code == 200, r.text
    code = harness["mailer"].sent[-1][1]
    r = client.post("/v1/auth/otp/verify", json={"email": email, "code": code})
    assert r.status_code == 200, r.text
    tokens = r.json()
    return tokens


def auth_headers(tokens):
    return {"Authorization": f"Bearer {tokens['access_token']}"}
