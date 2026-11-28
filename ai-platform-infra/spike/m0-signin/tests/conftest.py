"""Shared fixtures: an in-test RSA key, a fake JWKS and a token factory."""

from __future__ import annotations

import json
import time
from typing import Any, Callable

import jwt
import pytest
from cryptography.hazmat.primitives.asymmetric import rsa
from jwt.algorithms import RSAAlgorithm
from starlette.testclient import TestClient

from auth import JwksCache, TokenValidator
from config import Settings, load_settings
from server import create_app

TENANT = "11111111-2222-3333-4444-555555555555"
API_CLIENT_ID = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
CALLER_CLIENT_ID = "99999999-8888-7777-6666-555555555555"
IDENTIFIER_URI = f"api://{TENANT}/ai-platform-dev"
BASE_URL = "https://stub.example.com"
KID = "test-kid-1"

TokenFactory = Callable[..., str]


@pytest.fixture(scope="session")
def private_key() -> rsa.RSAPrivateKey:
    return rsa.generate_private_key(public_exponent=65537, key_size=2048)


@pytest.fixture(scope="session")
def other_private_key() -> rsa.RSAPrivateKey:
    return rsa.generate_private_key(public_exponent=65537, key_size=2048)


@pytest.fixture(scope="session")
def jwks_document(private_key: rsa.RSAPrivateKey) -> dict[str, Any]:
    jwk = json.loads(RSAAlgorithm.to_jwk(private_key.public_key()))
    return {"keys": [{**jwk, "kid": KID, "use": "sig", "alg": "RS256"}]}


@pytest.fixture
def env() -> dict[str, str]:
    return {
        "TENANT_ID": TENANT,
        "API_AUDIENCES": f"{IDENTIFIER_URI},{API_CLIENT_ID}",
        "PUBLIC_BASE_URL": BASE_URL,
        "SERVERS": "stub,servicenow",
    }


@pytest.fixture
def settings(env: dict[str, str]) -> Settings:
    return load_settings(env)


@pytest.fixture
def fetch_calls() -> list[str]:
    return []


@pytest.fixture
def validator(settings: Settings, jwks_document: dict[str, Any],
              fetch_calls: list[str]) -> TokenValidator:
    def fake_fetch(url: str) -> dict[str, Any]:
        fetch_calls.append(url)
        return jwks_document

    jwks = JwksCache(settings.jwks_url, fetch=fake_fetch)
    return TokenValidator(settings.token_issuer, settings.tenant_id, settings.api_audiences,
                          jwks, settings.required_scope, settings.required_role)


@pytest.fixture
def make_token(private_key: rsa.RSAPrivateKey) -> TokenFactory:
    def factory(key: rsa.RSAPrivateKey | None = None, kid: str = KID,
                drop: tuple[str, ...] = (), **overrides: Any) -> str:
        now = int(time.time())
        claims: dict[str, Any] = {
            "aud": API_CLIENT_ID,
            "iss": f"https://login.microsoftonline.com/{TENANT}/v2.0",
            "iat": now, "nbf": now, "exp": now + 3600,
            "tid": TENANT, "oid": "00000000-0000-0000-0000-0000000000aa",
            "azp": CALLER_CLIENT_ID, "scp": "mcp.invoke", "ver": "2.0",
            "name": "Test User", "preferred_username": "test.user@example.com",
        }
        claims.update(overrides)
        for name in drop:
            claims.pop(name, None)
        return jwt.encode(claims, key or private_key, algorithm="RS256", headers={"kid": kid})

    return factory


@pytest.fixture
def client(settings: Settings, validator: TokenValidator) -> TestClient:
    return TestClient(create_app(settings, validator))
