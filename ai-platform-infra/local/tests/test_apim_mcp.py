"""APIM MCP API: auth fragment and mcp-api policy behaviour."""

from __future__ import annotations

import pytest
from cryptography.hazmat.primitives.asymmetric import rsa
from starlette.testclient import TestClient

from tests.conftest import tool_call


def test_no_token_gets_401_pointing_at_server_metadata(client, stack):
    response = client.post(stack.mcp_path("jira"), json=tool_call("get_ticket"))
    assert response.status_code == 401
    assert response.headers["www-authenticate"] == (
        'Bearer resource_metadata="https://ai.example.test/dev/ai/mcp/jira'
        '/.well-known/oauth-protected-resource"'
    )


def test_metadata_is_anonymous_and_names_the_server(client, stack):
    response = client.get(f"{stack.mcp_path('jira')}/.well-known/oauth-protected-resource")
    assert response.status_code == 200
    body = response.json()
    assert body["resource"] == "https://ai.example.test/dev/ai/mcp/jira"
    assert body["authorization_servers"] == [stack.entra.issuer]
    assert body["scopes_supported"] == [f"{stack.entra.identifier_uri}/mcp.invoke"]


@pytest.mark.parametrize("overrides", [
    {"tid": "99999999-0000-4000-8000-000000000000"},
    {"aud": "api://someone-else"},
    {"exp": 1},
    {"iss": "https://sts.windows.net/00000000-0000-4000-8000-00000000000a/"},
    {"ver": "1.0"},
])
def test_bad_tokens_are_rejected(client, stack, auth, overrides):
    response = client.post(stack.mcp_path("jira"), json=tool_call("get_ticket"),
                           headers=auth("vdi-user", **overrides))
    assert response.status_code == 401


def test_token_signed_by_another_key_is_rejected(client, stack):
    forged = stack.entra.issue("vdi-user", signing_key=rsa.generate_private_key(65537, 2048))
    response = client.post(stack.mcp_path("jira"), json=tool_call("get_ticket"),
                           headers={"Authorization": f"Bearer {forged}"})
    assert response.status_code == 401


@pytest.mark.parametrize("persona", ["llm-only-user", "unassigned-app"])
def test_callers_without_mcp_permission_get_403(client, stack, auth, persona):
    response = client.post(stack.mcp_path("jira"), json=tool_call("get_ticket"),
                           headers=auth(persona))
    assert response.status_code == 403
    assert stack.upstreams["jira"].calls == []


def test_caller_cannot_forge_kill_or_request_id_headers(client, stack, auth):
    stack.named_values.kill_switch = "on"
    headers = {**auth("vdi-user"), "X-Aiplat-Killed": "false", "X-Aiplat-Request-Id": "forged"}
    response = client.post(stack.mcp_path("jira"), json=tool_call("get_ticket"), headers=headers)
    assert response.status_code == 403
    events = stack.hubs.read("mcp-exchanges")
    assert events and all(e["requestId"] != "forged" for e in events)


def test_empty_scp_counts_as_delegated_like_the_policy(client, stack, auth):
    """The policy tests ContainsKey("scp"): an empty scp with app roles is a user
    token without mcp.invoke, so 403."""
    response = client.post(stack.mcp_path("servicenow"), json=tool_call("get_ticket"),
                           headers=auth("chatbot-app", scp=""))
    assert response.status_code == 403
    assert stack.hubs.read("mcp-exchanges") == []  # refused by APIM, never reached the gateway


def test_gateway_refuses_calls_that_bypass_apim(stack, auth):
    """Header check only. A caller who reaches the gateway directly could forge the
    header; the real control is the network path (plan M3 exit criterion)."""
    direct = TestClient(stack.gateway.app())
    response = direct.post("/ai/mcp/jira", json=tool_call("get_ticket"), headers=auth("vdi-user"))
    assert response.status_code == 403
    assert stack.upstreams["jira"].calls == []


def test_get_and_delete_follow_stateless_streamable_http(client, stack, auth):
    path = stack.mcp_path("jira")
    assert client.get(path, headers=auth("vdi-user")).status_code == 405
    assert client.delete(path, headers=auth("vdi-user")).status_code == 204


def test_unknown_server_is_404(client, stack, auth):
    response = client.post(stack.mcp_path("payroll"), json=tool_call("x"), headers=auth("vdi-user"))
    assert response.status_code == 404


def test_every_caller_supplied_platform_header_is_dropped():
    from starlette.requests import Request

    from harness.apim_sim import _forward_headers

    scope = {"type": "http", "headers": [(b"x-aiplat-client", b"forged"),
                                         (b"X-AIPLAT-Anything", b"forged"),
                                         (b"host", b"evil"), (b"accept", b"application/json")]}
    assert _forward_headers(Request(scope)) == {"accept": "application/json"}
