"""HTTP behaviour of /ai/mcp/<server>: auth challenges, 405/204, origin check, logging."""

from __future__ import annotations

import logging

INIT = {"jsonrpc": "2.0", "id": 1, "method": "initialize",
        "params": {"protocolVersion": "2025-11-25", "capabilities": {},
                   "clientInfo": {"name": "test", "version": "1"}}}
STUB_METADATA = "https://stub.example.com/.well-known/oauth-protected-resource/ai/mcp/stub"


def auth(token):
    return {"Authorization": f"Bearer {token}"}


def test_unauthenticated_post_is_401_with_metadata_pointer(client):
    response = client.post("/ai/mcp/stub", json=INIT)
    assert response.status_code == 401
    challenge = response.headers["www-authenticate"]
    assert f'resource_metadata="{STUB_METADATA}"' in challenge
    assert "error=" not in challenge


def test_metadata_pointer_is_per_server(client):
    response = client.post("/ai/mcp/servicenow", json=INIT)
    assert "/.well-known/oauth-protected-resource/ai/mcp/servicenow" in response.headers["www-authenticate"]


def test_invalid_token_is_401_invalid_token(client, make_token):
    response = client.post("/ai/mcp/stub", json=INIT, headers=auth(make_token(aud="api://other")))
    assert response.status_code == 401
    assert 'error="invalid_token"' in response.headers["www-authenticate"]


def test_missing_scope_is_403(client, make_token):
    response = client.post("/ai/mcp/stub", json=INIT, headers=auth(make_token(scp="User.Read")))
    assert response.status_code == 403
    assert 'error="insufficient_scope"' in response.headers["www-authenticate"]


def test_initialize_then_whoami(client, make_token):
    headers = auth(make_token())
    init = client.post("/ai/mcp/stub", json=INIT, headers=headers)
    assert init.status_code == 200
    assert init.json()["result"]["protocolVersion"] == "2025-11-25"
    assert "mcp-session-id" not in init.headers
    note = client.post("/ai/mcp/stub", json={"jsonrpc": "2.0", "method": "notifications/initialized"},
                       headers={**headers, "MCP-Protocol-Version": "2025-11-25"})
    assert note.status_code == 202
    call = client.post("/ai/mcp/stub", headers={**headers, "MCP-Protocol-Version": "2025-11-25"},
                       json={"jsonrpc": "2.0", "id": 2, "method": "tools/call",
                             "params": {"name": "whoami", "arguments": {}}})
    claims = call.json()["result"]["structuredContent"]
    assert claims["kind"] == "delegated"
    assert claims["server"] == "stub"


def test_app_only_token_accepted(client, make_token):
    token = make_token(drop=("scp",), roles=["Mcp.Invoke"])
    assert client.post("/ai/mcp/stub", json=INIT, headers=auth(token)).status_code == 200


def test_get_is_405(client, make_token):
    response = client.get("/ai/mcp/stub", headers=auth(make_token()))
    assert response.status_code == 405
    assert response.headers["allow"] == "POST, DELETE"


def test_delete_is_204(client, make_token):
    assert client.delete("/ai/mcp/stub", headers=auth(make_token())).status_code == 204


def test_unauthenticated_get_is_401(client):
    assert client.get("/ai/mcp/stub").status_code == 401


def test_unknown_server_is_404(client, make_token):
    assert client.post("/ai/mcp/nope", json=INIT, headers=auth(make_token())).status_code == 404


def test_bad_json_is_400(client, make_token):
    response = client.post("/ai/mcp/stub", content=b"{not json", headers=auth(make_token()))
    assert response.status_code == 400
    assert response.json()["error"]["code"] == -32700


def test_foreign_origin_is_403(client, make_token):
    headers = {**auth(make_token()), "Origin": "https://evil.example"}
    assert client.post("/ai/mcp/stub", json=INIT, headers=headers).status_code == 403


def test_claude_origin_allowed(client, make_token):
    headers = {**auth(make_token()), "Origin": "https://claude.ai"}
    assert client.post("/ai/mcp/stub", json=INIT, headers=headers).status_code == 200


def test_healthz(client):
    assert client.get("/healthz").text == "ok"


def test_logs_never_contain_token(client, make_token, caplog):
    good, bad = make_token(), make_token(aud="api://other")
    with caplog.at_level(logging.INFO, logger="m0.stub"):
        client.post("/ai/mcp/stub", json=INIT, headers=auth(good))
        client.post("/ai/mcp/stub", json=INIT, headers=auth(bad))
        client.post("/ai/mcp/stub", json=INIT)
    text = caplog.text
    assert len(caplog.records) == 3
    for token in (good, bad):
        assert token not in text
        assert token.split(".")[2] not in text
    assert "status=200" in text and "status=401" in text
