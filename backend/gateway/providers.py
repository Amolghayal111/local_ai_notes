"""Provider adapters. The client never calls a provider directly; the
gateway sends only redacted text through one of these adapters.

- ``OpenAICompatibleProvider``: any OpenAI-compatible chat-completions
  endpoint (DeepSeek default) configured by env vars.
- ``MockProvider``: deterministic dev/test provider. It echoes the
  (redacted) input head, which lets tests prove redaction happened
  before the provider call and rehydration after it.
"""

from __future__ import annotations

from typing import Protocol

import httpx


class ProviderError(Exception):
    pass


class TextProvider(Protocol):
    name: str

    async def complete(self, system_prompt: str, user_text: str) -> str: ...


class MockProvider:
    name = "mock"

    def __init__(self) -> None:
        self.last_system_prompt: str | None = None
        self.last_user_text: str | None = None
        self.calls = 0

    async def complete(self, system_prompt: str, user_text: str) -> str:
        self.calls += 1
        self.last_system_prompt = system_prompt
        self.last_user_text = user_text
        head = " ".join(user_text.split())[:280]
        return f"Summary: {head}"


class OpenAICompatibleProvider:
    name = "openai-compatible"

    def __init__(self, base_url: str, api_key: str, model: str) -> None:
        self._url = base_url.rstrip("/") + "/chat/completions"
        self._api_key = api_key
        self._model = model

    async def complete(self, system_prompt: str, user_text: str) -> str:
        payload = {
            "model": self._model,
            "messages": [
                {"role": "system", "content": system_prompt},
                {"role": "user", "content": user_text},
            ],
            "temperature": 0.2,
            "max_tokens": 800,
        }
        headers = {
            "Authorization": f"Bearer {self._api_key}",
            "Content-Type": "application/json",
        }
        try:
            async with httpx.AsyncClient(timeout=60) as client:
                response = await client.post(self._url, json=payload, headers=headers)
                response.raise_for_status()
                data = response.json()
        except (httpx.HTTPError, ValueError) as exc:
            raise ProviderError("provider request failed") from exc
        try:
            return str(data["choices"][0]["message"]["content"]).strip()
        except (KeyError, IndexError, TypeError) as exc:
            raise ProviderError("unexpected provider response") from exc


def build_provider(settings) -> TextProvider:
    mode = settings.provider_mode.lower()
    if mode == "mock":
        return MockProvider()
    if mode == "openai" or (
        mode == "auto" and settings.provider_base_url and settings.provider_api_key
    ):
        return OpenAICompatibleProvider(
            settings.provider_base_url,
            settings.provider_api_key,
            settings.provider_model,
        )
    return MockProvider()
