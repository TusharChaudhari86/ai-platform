"""The manual-run server: token endpoint, state switches, outbox replay."""

from __future__ import annotations

import pytest
from starlette.testclient import TestClient

from run_local import create_app
from tests.conftest import tool_call


@pytest.fixture
def local(stack) -> TestClient:
    return TestClient(create_app(stack))


def _token(local, stack, persona="vdi-user"):
    return local.post(f"/entra/{stack.entra.tenant_id}/oauth2/v2.0/token", data={"persona": persona})


def test_token_endpoint_issues_usable_tokens(local, stack):
    token = _token(local, stack).json()["access_token"]
    response = local.post(stack.mcp_path("jira"), json=tool_call("get_ticket"),
                          headers={"Authorization": f"Bearer {token}"})
    assert response.status_code == 200


def test_token_endpoint_rejects_unknown_persona(local, stack):
    response = _token(local, stack, "admin")
    assert response.status_code == 400
    assert "vdi-user" in response.json()["personas"]


def test_jwks_is_served(local, stack):
    keys = local.get(f"/entra/{stack.entra.tenant_id}/discovery/v2.0/keys").json()["keys"]
    assert keys[0]["kid"] == stack.entra.kid and "d" not in keys[0]


def test_state_switches_drive_the_stack(local, stack):
    state = local.post("/_local/state", json={"kill_switch": "on", "varonis_delay": 1,
                                              "event_hubs_down": True}).json()
    assert state["kill_switch"] == "on" and state["varonis_delay"] == 1.0
    assert stack.named_values.kill_switch == "on" and stack.hubs.down


def test_state_rejects_unknown_fields(local):
    assert local.post("/_local/state", json={"debug": True}).status_code == 400


def test_outbox_replay_endpoint(local, stack):
    stack.hubs.down = True
    token = _token(local, stack).json()["access_token"]
    local.post(stack.mcp_path("jira"), json=tool_call("get_ticket"),
               headers={"Authorization": f"Bearer {token}"})
    stack.hubs.down = False
    assert local.post("/_local/outbox/replay", json={}).json() == {"replayed": 2}


def test_state_requires_json_so_a_browser_form_cannot_flip_it(local, stack):
    stack.named_values.kill_switch = "on"
    response = local.post("/_local/state", data={"kill_switch": "off"})
    assert response.status_code == 415
    assert stack.named_values.kill_switch == "on"
    assert local.post("/_local/outbox/replay").status_code == 415


@pytest.mark.parametrize("body", [{"event_hubs_down": "false"}, {"kill_switch": 1},
                                  {"varonis_delay": -1}, {"varonis_delay": True}, ["x"]])
def test_state_rejects_wrong_types(local, stack, body):
    assert local.post("/_local/state", json=body).status_code == 400
    assert stack.hubs.down is False
