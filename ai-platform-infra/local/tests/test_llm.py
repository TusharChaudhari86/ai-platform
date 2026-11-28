"""LLM API (D1): tiers, token limit, APIM identity to the model, metadata-only audit."""

from __future__ import annotations

import httpx
import pytest

from harness.apim_sim import ApimConfig, _usage
from tests.conftest import chat


def test_caller_token_is_replaced_by_apim_identity(client, stack, auth):
    response = client.post(stack.llm_path(), json=chat(), headers=auth("vdi-user"))
    assert response.status_code == 200
    assert stack.openai.received_auth == ["Bearer apim-managed-identity"]


def test_audit_event_is_metadata_only(client, stack, auth):
    client.post(stack.llm_path(), json=chat(), headers=auth("chatbot-app"))
    [event] = stack.hubs.read("llm-audit")
    assert event["tier"] == "standard" and event["delegated"] is False
    assert event["decision"] == "forwarded" and event["status"] == 200
    assert "summarise" not in str(event)


@pytest.mark.parametrize("persona,tier", [("vdi-user", "standard"), ("power-user", "high"),
                                          ("chatbot-app", "standard")])
def test_tier_comes_from_scp_or_roles(client, stack, auth, persona, tier):
    client.post(stack.llm_path(), json=chat(), headers=auth(persona))
    assert stack.hubs.read("llm-audit")[-1]["tier"] == tier


def test_caller_without_llm_permission_is_refused(client, stack, auth):
    assert client.post(stack.llm_path(), json=chat(),
                       headers=auth("unassigned-app")).status_code == 403
    assert stack.openai.received_auth == []


def test_lost_audit_event_does_not_fail_the_call_but_is_counted(client, stack, auth):
    stack.hubs.down = True
    assert client.post(stack.llm_path(), json=chat(), headers=auth("vdi-user")).status_code == 200
    assert stack.apim.dropped_audit_events == 1


@pytest.fixture
def apim_config() -> ApimConfig:
    return ApimConfig(standard_tpm=1000, high_tpm=5000)


def test_token_limit_applies_per_client_after_usage(client, stack, auth, clock):
    stack.openai.total_tokens = 600
    codes = [client.post(stack.llm_path(), json=chat(), headers=auth("chatbot-app")).status_code
             for _ in range(3)]
    assert codes == [200, 200, 429]
    clock.advance(60)
    assert client.post(stack.llm_path(), json=chat(),
                       headers=auth("chatbot-app")).status_code == 200


def test_finding_delegated_users_share_their_client_token_budget(client, stack, auth):
    """Plan §9.4 keys llm-token-limit on client ID. Every VDI user signs in through
    one public client, so one heavy user exhausts the budget for all of them, and a
    high-tier user spends the standard users' budget. Kept as a record of current
    behaviour; see the README's findings."""
    stack.openai.total_tokens = 600
    for _ in range(2):
        client.post(stack.llm_path(), json=chat(), headers=auth("power-user"))
    assert client.post(stack.llm_path(), json=chat(),
                       headers=auth("vdi-user")).status_code == 429


def test_missing_or_null_usage_counts_as_zero():
    assert _usage(httpx.Response(200, json={"usage": None})) == 0
    assert _usage(httpx.Response(200, text="data: {}")) == 0
    assert _usage(httpx.Response(200, json=[1])) == 0
