"""D13: two named values; MCP refusals are still captured, LLM refusals are logged."""

from __future__ import annotations

import pytest

from harness.mock_entra import CHATBOT_CLIENT_ID
from tests.conftest import chat, tool_call


def _mcp(client, stack, auth, persona="vdi-user", server="jira"):
    return client.post(stack.mcp_path(server), json=tool_call("get_ticket"), headers=auth(persona))


def test_global_switch_refuses_and_records_both_phases(client, stack, auth):
    stack.named_values.kill_switch = " ON "
    response = _mcp(client, stack, auth)
    assert response.status_code == 403
    assert response.json()["error"]["message"] == "disabled by kill switch"
    assert stack.upstreams["jira"].calls == []
    assert stack.varonis.checks == []
    phases = [(e["phase"], e.get("killed"), e.get("decision"))
              for e in stack.hubs.read("mcp-exchanges")]
    assert phases == [("request", True, None), ("response", None, "disabled by kill switch")]


def test_kill_list_by_client_id_stops_only_that_app(client, stack, auth):
    stack.named_values.kill_list = f" {CHATBOT_CLIENT_ID.upper()} "
    assert _mcp(client, stack, auth, "chatbot-app", "servicenow").status_code == 403
    assert _mcp(client, stack, auth, "vdi-user", "servicenow").status_code == 200


def test_kill_list_ignores_spaces_inside_entries_like_the_policy(client, stack, auth):
    stack.named_values.kill_list = "jira, service now"
    assert _mcp(client, stack, auth, server="servicenow").status_code == 403


def test_kill_list_by_server_name_stops_only_that_server(client, stack, auth):
    stack.named_values.kill_list = "servicenow"
    assert _mcp(client, stack, auth, server="servicenow").status_code == 403
    assert _mcp(client, stack, auth, server="jira").status_code == 200


@pytest.mark.parametrize("value", ["off", "", "true", "1"])
def test_only_on_enables_the_global_switch(client, stack, auth, value):
    stack.named_values.kill_switch = value
    assert _mcp(client, stack, auth).status_code == 200


def test_llm_refused_directly_by_apim_and_logged(client, stack, auth):
    stack.named_values.kill_switch = "on"
    response = client.post(stack.llm_path(), json=chat(), headers=auth("vdi-user"))
    assert response.status_code == 403
    assert stack.openai.received_auth == []
    [event] = stack.hubs.read("llm-audit")
    assert event["decision"] == "killed"


def test_server_name_in_kill_list_does_not_stop_the_llm_path(client, stack, auth):
    stack.named_values.kill_list = "jira"
    assert client.post(stack.llm_path(), json=chat(), headers=auth("vdi-user")).status_code == 200
