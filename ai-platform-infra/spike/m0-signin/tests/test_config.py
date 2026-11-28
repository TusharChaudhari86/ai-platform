"""Environment parsing."""

from __future__ import annotations

import pytest

from config import ConfigError, load_settings
from tests.conftest import TENANT


def test_defaults(settings):
    assert settings.servers == ("stub", "servicenow")
    assert settings.token_issuer == f"https://login.microsoftonline.com/{TENANT}/v2.0"
    assert settings.authorization_server == settings.token_issuer
    assert settings.jwks_url == f"https://login.microsoftonline.com/{TENANT}/discovery/v2.0/keys"
    assert settings.required_scope == "mcp.invoke"
    assert settings.required_role == "Mcp.Invoke"


def test_scope_template_expands_per_server(settings):
    assert settings.scope_for("stub") == "https://stub.example.com/ai/mcp/stub/mcp.invoke"


def test_fixed_scope(env):
    settings = load_settings({**env, "SCOPE": f"api://{TENANT}/ai-platform-dev/mcp.invoke"})
    assert settings.scope_for("stub") == f"api://{TENANT}/ai-platform-dev/mcp.invoke"
    assert settings.required_scope == "mcp.invoke"


def test_trailing_slash_stripped(env):
    assert load_settings({**env, "PUBLIC_BASE_URL": "https://Stub.Example.com/"}).public_base_url \
        == "https://stub.example.com"


@pytest.mark.parametrize("key, value", [
    ("TENANT_ID", "contoso.onmicrosoft.com"),
    ("TENANT_ID", ""),
    ("API_AUDIENCES", ""),
    ("PUBLIC_BASE_URL", "http://stub.example.com"),
    ("PUBLIC_BASE_URL", "https://stub.example.com/prefix"),
    ("SERVERS", "Bad_Name"),
])
def test_invalid_env_rejected(env, key, value):
    with pytest.raises(ConfigError):
        load_settings({**env, key: value})


def test_localhost_http_allowed(env):
    assert load_settings({**env, "PUBLIC_BASE_URL": "http://localhost:8000"}).public_base_url \
        == "http://localhost:8000"
