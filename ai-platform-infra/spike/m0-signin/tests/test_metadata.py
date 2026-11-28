"""RFC 9728 metadata documents and WWW-Authenticate challenges."""

from __future__ import annotations

from metadata import protected_resource_metadata, www_authenticate
from tests.conftest import TENANT

STUB_RESOURCE = "https://stub.example.com/ai/mcp/stub"
STUB_METADATA = "https://stub.example.com/.well-known/oauth-protected-resource/ai/mcp/stub"


def test_metadata_document_fields(settings):
    doc = protected_resource_metadata(settings, "stub")
    assert doc["resource"] == STUB_RESOURCE
    assert doc["authorization_servers"] == [f"https://login.microsoftonline.com/{TENANT}/v2.0"]
    assert doc["scopes_supported"] == [f"{STUB_RESOURCE}/mcp.invoke"]
    assert doc["bearer_methods_supported"] == ["header"]


def test_metadata_is_per_server(settings):
    doc = protected_resource_metadata(settings, "servicenow")
    assert doc["resource"] == "https://stub.example.com/ai/mcp/servicenow"


def test_authorization_server_override(env):
    from config import load_settings

    override = f"https://login.microsoftonline.com/{TENANT}/oauth21/2026-08"
    settings = load_settings({**env, "AUTHORIZATION_SERVER": override})
    assert protected_resource_metadata(settings, "stub")["authorization_servers"] == [override]


def test_challenge_without_token_has_no_error(settings):
    value = www_authenticate(settings, "stub")
    assert value.startswith("Bearer ")
    assert f'resource_metadata="{STUB_METADATA}"' in value
    assert f'scope="{STUB_RESOURCE}/mcp.invoke"' in value
    assert "error=" not in value


def test_challenge_with_error(settings):
    value = www_authenticate(settings, "stub", "insufficient_scope")
    assert 'error="insufficient_scope"' in value
    assert "resource_metadata=" in value


def test_metadata_endpoint_served_unauthenticated(client):
    response = client.get("/.well-known/oauth-protected-resource/ai/mcp/stub")
    assert response.status_code == 200
    assert response.json()["resource"] == STUB_RESOURCE


def test_metadata_endpoint_unknown_server(client):
    assert client.get("/.well-known/oauth-protected-resource/ai/mcp/nope").status_code == 404


def test_root_metadata_not_served(client):
    # Per-server paths only (plan D14); there is no aggregated resource.
    assert client.get("/.well-known/oauth-protected-resource").status_code == 404
