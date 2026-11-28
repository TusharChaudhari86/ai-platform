"""D7 capture: request before checks, response after, no secrets, outbox fallback."""

from __future__ import annotations

from dataclasses import replace

import httpx

from harness.stack import VENDOR_SECRET
from tests.conftest import tool_call


def _call(client, stack, headers, args=None):
    return client.post(stack.mcp_path("servicenow"), json=tool_call("get_ticket", args),
                       headers=headers)


def test_request_is_recorded_even_when_policy_denies(client, stack, auth):
    _call(client, stack, auth("vdi-user"), {"q": "CONFIDENTIAL"})
    request_event, response_event = stack.hubs.read("mcp-exchanges")
    assert request_event["phase"] == "request" and request_event["verdicts"] == []
    assert request_event["body"]["params"]["arguments"] == {"q": "CONFIDENTIAL"}
    assert response_event["status"] == 403
    assert response_event["requestId"] == request_event["requestId"]


def test_events_carry_identity_but_no_tokens_or_secrets(client, stack, auth, tmp_path):
    headers = auth("vdi-user")
    _call(client, stack, headers)
    client.post(stack.mcp_path("jira"), json=tool_call("get_ticket"), headers=headers)
    client.post(stack.llm_path(), json={"messages": []}, headers=headers)
    everything = "".join(p.read_text() for p in tmp_path.rglob("*") if p.is_file())
    token = headers["Authorization"].split()[1]
    for secret in (token, VENDOR_SECRET, "obo.", "apim-managed-identity"):
        assert secret not in everything
    assert stack.entra.issue("vdi-user").split(".")[0] not in everything  # no JWT header either
    first = stack.hubs.read("mcp-exchanges")[0]
    assert first["clientId"] and first["callerOid"] and first["delegated"] is True


def test_transient_send_failures_are_retried(client, stack, auth):
    stack.hubs.fail_next(2)
    assert _call(client, stack, auth("vdi-user")).status_code == 200
    assert len(stack.hubs.read("mcp-exchanges")) == 2
    assert stack.outbox.pending() == []


def test_event_hubs_down_falls_back_to_outbox_and_replays(client, stack, auth):
    stack.hubs.down = True
    assert _call(client, stack, auth("vdi-user")).status_code == 200
    assert len(stack.outbox.pending()) == 2
    stack.hubs.down = False
    assert stack.outbox.replay(stack.hubs) == 2
    assert stack.outbox.pending() == []
    assert [e["phase"] for e in stack.hubs.read("mcp-exchanges")] == ["request", "response"]


def test_no_capture_path_means_no_call(client, stack, auth):
    stack.hubs.down = True
    stack.outbox.down = True
    assert _call(client, stack, auth("vdi-user")).status_code == 503
    assert stack.upstreams["servicenow"].calls == []
    assert stack.varonis.checks == []


def test_outbox_replay_keeps_write_order(stack):
    stack.hubs.down = True
    for n in range(25):
        stack.outbox.write("mcp-exchanges", {"n": n})
    stack.hubs.down = False
    stack.outbox.replay(stack.hubs)
    assert [e["n"] for e in stack.hubs.read("mcp-exchanges")] == list(range(25))


def test_third_failure_falls_through_to_outbox(client, stack, auth):
    stack.hubs.fail_next(3)
    assert _call(client, stack, auth("vdi-user")).status_code == 200
    assert len(stack.outbox.pending()) == 1  # request went to outbox, response to the hub
    assert [e["phase"] for e in stack.hubs.read("mcp-exchanges")] == ["response"]


def test_response_capture_failure_errors_after_the_tool_ran(client, stack, auth):
    """Plan §4: no capture path means the call errors, even though the tool already ran."""
    upstream = stack.upstreams["servicenow"].app()

    async def run_then_lose_capture(scope, receive, send):
        await upstream(scope, receive, send)
        stack.hubs.down = True
        stack.outbox.down = True

    entry = stack.gateway._servers["servicenow"]
    stack.gateway._servers["servicenow"] = replace(entry, upstream=httpx.AsyncClient(
        transport=httpx.ASGITransport(app=run_then_lose_capture), base_url="http://up"))
    assert _call(client, stack, auth("vdi-user")).status_code == 503
    assert len(stack.upstreams["servicenow"].calls) == 1
    assert [e["phase"] for e in stack.hubs.read("mcp-exchanges")] == ["request"]


def test_malformed_body_is_captured_before_refusal(client, stack, auth):
    response = client.post(stack.mcp_path("servicenow"), content=b"not json",
                           headers={**auth("vdi-user"), "Content-Type": "application/json"})
    assert response.status_code == 400
    request_event, response_event = stack.hubs.read("mcp-exchanges")
    assert request_event["body"] == {"raw": "not json"}
    assert response_event["status"] == 400


def test_batch_body_is_captured_and_refused(client, stack, auth):
    response = client.post(stack.mcp_path("servicenow"), json=[tool_call("get_ticket")],
                           headers=auth("vdi-user"))
    assert response.status_code == 400
    assert isinstance(stack.hubs.read("mcp-exchanges")[0]["body"], list)
    assert stack.upstreams["servicenow"].calls == []


def test_kill_refusal_wins_over_a_malformed_body(client, stack, auth):
    stack.named_values.kill_switch = "on"
    response = client.post(stack.mcp_path("servicenow"), content=b"{",
                           headers={**auth("vdi-user"), "Content-Type": "application/json"})
    assert response.status_code == 403
