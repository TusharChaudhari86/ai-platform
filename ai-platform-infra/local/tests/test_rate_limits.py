"""APIM rate-limit-by-key: per user for delegated tokens, per client for apps."""

from __future__ import annotations

import pytest

from harness.apim_sim import ApimConfig
from tests.conftest import tool_call


@pytest.fixture
def apim_config() -> ApimConfig:
    return ApimConfig(user_calls_per_minute=2, app_calls_per_minute=3)


def test_users_on_a_shared_client_are_rate_limited_individually(client, stack, auth, clock):
    path, call = stack.mcp_path("jira"), tool_call("get_ticket")
    assert [client.post(path, json=call, headers=auth("vdi-user")).status_code
            for _ in range(3)] == [200, 200, 429]
    # Same VDI client ID, different user: own counter.
    assert client.post(path, json=call, headers=auth("power-user")).status_code == 200
    clock.advance(60)
    assert client.post(path, json=call, headers=auth("vdi-user")).status_code == 200


def test_apps_are_rate_limited_by_client_id(client, stack, auth):
    path, call = stack.mcp_path("servicenow"), tool_call("get_ticket")
    codes = [client.post(path, json=call, headers=auth("chatbot-app")).status_code
             for _ in range(4)]
    assert codes == [200, 200, 200, 429]
