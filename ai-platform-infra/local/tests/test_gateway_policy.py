"""mcp-gateway stages 2-4: server access, Varonis policy (D12), credentials."""

from __future__ import annotations

from dataclasses import replace

import httpx
from starlette.applications import Starlette
from starlette.responses import JSONResponse, PlainTextResponse
from starlette.routing import Route

from harness.stack import VENDOR_SECRET
from tests.conftest import rpc, tool_call


def _call(client, stack, auth, tool, args=None, persona="vdi-user", server="servicenow"):
    return client.post(stack.mcp_path(server), json=tool_call(tool, args), headers=auth(persona))


def _verdicts(stack):
    return [e["verdicts"] for e in stack.hubs.read("mcp-exchanges") if e["phase"] == "response"][-1]


def test_allowed_call_checks_both_directions_and_uses_vendor_secret(client, stack, auth):
    response = _call(client, stack, auth, "get_ticket", {"id": "INC1"})
    assert response.status_code == 200
    assert '"INC1"' in response.json()["result"]["content"][0]["text"]
    assert [c["direction"] for c in stack.varonis.checks] == ["request", "response"]
    assert stack.upstreams["servicenow"].received_auth == [f"Bearer {VENDOR_SECRET}"]
    assert [v["reason"] for v in _verdicts(stack)] == ["allow", "allow"]


def test_obo_server_gets_a_token_for_this_user_not_the_caller_token(client, stack, auth):
    headers = auth("vdi-user")
    client.post(stack.mcp_path("jira"), json=tool_call("get_ticket"), headers=headers)
    [sent] = stack.upstreams["jira"].received_auth
    assert sent.startswith("Bearer obo.jira.")
    assert sent != headers["Authorization"]


def test_denied_arguments_never_reach_the_server(client, stack, auth):
    response = _call(client, stack, auth, "get_ticket", {"q": "CONFIDENTIAL plan"})
    assert response.status_code == 403
    assert stack.upstreams["servicenow"].calls == []


def test_denied_result_is_withheld_from_the_caller(client, stack, auth):
    stack.upstreams["servicenow"].result_text = "salary data CONFIDENTIAL"
    response = _call(client, stack, auth, "get_ticket")
    assert response.status_code == 403
    assert "CONFIDENTIAL" not in response.text
    assert len(stack.upstreams["servicenow"].calls) == 1


def test_timeout_on_read_tool_fails_open_and_is_recorded(client, stack, auth):
    stack.varonis.delay_seconds = 0.5
    assert _call(client, stack, auth, "get_ticket").status_code == 200
    assert [v["reason"] for v in _verdicts(stack)] == ["timeout_fail_open", "timeout_fail_open"]


def test_timeout_on_write_tool_fails_closed(client, stack, auth):
    stack.varonis.delay_seconds = 0.5
    assert _call(client, stack, auth, "create_ticket").status_code == 403
    assert stack.upstreams["servicenow"].calls == []
    assert [v["reason"] for v in _verdicts(stack)] == ["timeout_fail_closed"]


def test_unclassified_tool_is_treated_as_write(client, stack, auth):
    stack.varonis.delay_seconds = 0.5
    assert _call(client, stack, auth, "bulk_export").status_code == 403


def test_varonis_error_never_fails_open_even_for_reads(client, stack, auth):
    stack.varonis.fail = True
    assert _call(client, stack, auth, "get_ticket").status_code == 403
    assert [v["reason"] for v in _verdicts(stack)] == ["error"]


def test_non_tool_methods_skip_policy(client, stack, auth):
    response = client.post(stack.mcp_path("servicenow"), json=rpc("tools/list"),
                           headers=auth("vdi-user"))
    assert response.status_code == 200
    assert stack.varonis.checks == []


def test_api_key_server_requires_entitlement(client, stack, auth):
    assert _call(client, stack, auth, "get_ticket", persona="power-user").status_code == 403
    assert _call(client, stack, auth, "get_ticket", persona="chatbot-app").status_code == 200


def test_app_only_caller_cannot_use_an_obo_server(client, stack, auth):
    response = _call(client, stack, auth, "get_ticket", persona="chatbot-app", server="jira")
    assert response.status_code == 403
    assert "signed-in user" in response.json()["error"]["message"]


def test_missing_vault_secret_is_a_502_not_an_unauthenticated_call(client, stack, auth):
    stack.gateway._vault.clear()
    assert _call(client, stack, auth, "get_ticket").status_code == 502
    assert stack.upstreams["servicenow"].calls == []


class _RaisingTransport(httpx.AsyncBaseTransport):
    async def handle_async_request(self, request: httpx.Request) -> httpx.Response:
        raise httpx.ReadTimeout("slow", request=request)


def test_client_side_timeout_counts_as_timeout_not_error(client, stack, auth):
    stack.gateway._varonis = httpx.AsyncClient(transport=_RaisingTransport(),
                                               base_url="http://varonis.local")
    assert _call(client, stack, auth, "get_ticket").status_code == 200
    assert [v["reason"] for v in _verdicts(stack)] == ["timeout_fail_open", "timeout_fail_open"]
    assert _call(client, stack, auth, "create_ticket").status_code == 403


def _swap_upstream(stack, app):
    entry = stack.gateway._servers["servicenow"]
    client = httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://up")
    stack.gateway._servers["servicenow"] = replace(entry, upstream=client)


def test_upstream_error_is_a_recorded_502_not_a_200(client, stack, auth):
    async def broken(_):
        return JSONResponse({"jsonrpc": "2.0", "id": 1, "result": {}}, status_code=500)

    _swap_upstream(stack, Starlette(routes=[Route("/mcp", broken, methods=["POST"])]))
    assert _call(client, stack, auth, "get_ticket").status_code == 502
    last = stack.hubs.read("mcp-exchanges")[-1]
    assert last["phase"] == "response" and last["status"] == 502


def test_upstream_non_json_is_a_recorded_502(client, stack, auth):
    async def html(_):
        return PlainTextResponse("<html>gateway timeout</html>")

    _swap_upstream(stack, Starlette(routes=[Route("/mcp", html, methods=["POST"])]))
    assert _call(client, stack, auth, "get_ticket").status_code == 502
    assert stack.hubs.read("mcp-exchanges")[-1]["status"] == 502


def test_entitlement_refusal_is_captured(client, stack, auth):
    _call(client, stack, auth, "get_ticket", persona="power-user")
    last = stack.hubs.read("mcp-exchanges")[-1]
    assert last["status"] == 403 and last["decision"] == "caller not entitled to this server"
