"""Unit tests for grant_access.py: no Azure, no Terraform; Graph is faked."""

from __future__ import annotations

import sys
from pathlib import Path
from typing import Any

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import grant_access as ga

GROUPS: dict[str, Any] = {
    "LLM": {"display_name": "RES-AIPLAT-DEV-LLM", "object_id": "g-llm", "llm_models": ["gpt-5-mini"], "mcp_servers": [], "sso_apps": []},
    "MCP": {"display_name": "RES-AIPLAT-DEV-MCP", "object_id": "g-mcp", "llm_models": [], "mcp_servers": ["echo"], "sso_apps": []},
    "SSO": {
        "display_name": "RES-AIPLAT-DEV-SSO",
        "object_id": "g-sso",
        "llm_models": [],
        "mcp_servers": [],
        "sso_apps": ["ai-platform-poc"],
    },
}


class FakeGraph:
    """Records calls and answers like Microsoft Graph."""

    def __init__(self, users: list[dict[str, str]], members: set[tuple[str, str]] | None = None) -> None:
        self.users = users
        self.members = members or set()
        self.calls: list[tuple[str, str]] = []

    def __call__(self, method: str, path: str, body: dict[str, Any] | None = None) -> tuple[int, dict[str, Any]]:
        self.calls.append((method, path))
        if method == "GET" and path.startswith("/users?"):
            return 200, {"value": self.users}
        if method == "POST" and path.endswith("/members/$ref"):
            group = path.split("/")[2]
            user = body["@odata.id"].rsplit("/", 1)[1] if body else ""
            if (group, user) in self.members:
                return 400, {
                    "error": {
                        "message": "One or more added object references already exist for the following modified properties: 'members'."
                    }
                }
            self.members.add((group, user))
            return 204, {}
        if method == "DELETE":
            group, user = path.split("/")[2], path.split("/")[4]
            if (group, user) not in self.members:
                return 404, {"error": {"message": "Resource does not exist."}}
            self.members.discard((group, user))
            return 204, {}
        raise AssertionError(f"unexpected call {method} {path}")


def test_parse_access_accepts_keys_case_insensitively() -> None:
    assert ga.parse_access("llm, MCP", GROUPS) == ["LLM", "MCP"]


def test_parse_access_rejects_unknown_keys() -> None:
    with pytest.raises(ga.AccessError, match="Unknown access 'JIRA'. Choose from: LLM, MCP, SSO"):
        ga.parse_access("jira", GROUPS)


@pytest.mark.parametrize("bad", ["", "not-an-email", "a'b@contoso.com", "a@b"])
def test_user_must_look_like_an_email_or_upn(bad: str) -> None:
    with pytest.raises(ga.AccessError):
        ga.validate_user(bad)


def test_user_filter_matches_upn_mail_and_other_mails() -> None:
    assert ga.user_filter("jdoe@contoso.com") == (
        "userPrincipalName eq 'jdoe@contoso.com' or mail eq 'jdoe@contoso.com' " "or otherMails/any(m:m eq 'jdoe@contoso.com')"
    )


def test_find_user_needs_exactly_one_match() -> None:
    with pytest.raises(ga.AccessError, match="No user"):
        ga.find_user(FakeGraph([]), "jdoe@contoso.com")
    with pytest.raises(ga.AccessError, match="2 users"):
        ga.find_user(FakeGraph([{"id": "u1"}, {"id": "u2"}]), "jdoe@contoso.com")
    assert ga.find_user(FakeGraph([{"id": "u1", "displayName": "J Doe"}]), "jdoe@contoso.com")["id"] == "u1"


def test_add_is_idempotent() -> None:
    graph = FakeGraph([], {("g-llm", "u1")})
    assert ga.add_member(graph, "g-llm", "u1") == "already a member"
    assert ga.add_member(graph, "g-mcp", "u1") == "added"
    assert ("g-mcp", "u1") in graph.members


def test_remove_is_idempotent() -> None:
    graph = FakeGraph([], {("g-llm", "u1")})
    assert ga.remove_member(graph, "g-llm", "u1") == "removed"
    assert ga.remove_member(graph, "g-llm", "u1") == "not a member"


def test_unexpected_graph_errors_are_raised_with_context() -> None:
    def failing(method: str, path: str, body: dict[str, Any] | None = None) -> tuple[int, dict[str, Any]]:
        return 403, {"error": {"message": "Insufficient privileges to complete the operation."}}

    with pytest.raises(ga.AccessError, match="HTTP 403: Insufficient privileges"):
        ga.add_member(failing, "g-llm", "u1")


def test_describe_lists_what_a_group_grants() -> None:
    assert ga.describe(GROUPS["LLM"]) == "LLM models: gpt-5-mini"
    assert ga.describe(GROUPS["SSO"]) == "SSO apps: ai-platform-poc"
