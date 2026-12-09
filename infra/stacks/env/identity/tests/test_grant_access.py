"""Unit tests for grant_access.py: no Azure, no Terraform; Graph is faked."""

from __future__ import annotations

import json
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


# --- Access-change events (logging plan L7) ----------------------------------------

GROUP = {"display_name": "RES-AIPLAT-DEV-LLM", "object_id": "g-1"}
PERSON = {"id": "u-1", "userPrincipalName": "jdoe@contoso.com"}


def test_access_event_is_a_typed_cloud_event_with_ids_only() -> None:
    event = ga.access_event("dev", "added", GROUP, PERSON, "op-1", "REQ-42")
    assert event["type"] == "com.aiplat.access.change.v1" and event["source"] == "/aiplat/dev/grant-access"
    assert event["data"] == {"action": "add", "group_name": "RES-AIPLAT-DEV-LLM", "group_id": "g-1", "member_oid": "u-1",
                             "member_upn": "jdoe@contoso.com", "operator_oid": "op-1", "reason": "REQ-42", "result": "success"}
    assert ga.access_event("dev", "not a member", GROUP, PERSON, "op-1", "x")["data"]["result"] == "no-op"


def test_unsent_events_are_spooled_and_sent_first_next_time(tmp_path: Path) -> None:
    spool = tmp_path / "spool"
    first = ga.access_event("dev", "added", GROUP, PERSON, "op", "r1")
    second = ga.access_event("dev", "removed", GROUP, PERSON, "op", "r2")

    def down(_: dict[str, Any]) -> None:
        raise ConnectionError("hub down")

    assert ga.send_or_spool([first], down, spool) == 0 and spool.exists()
    sent: list[dict[str, Any]] = []
    assert ga.send_or_spool([second], sent.append, spool) == 2
    assert [e["id"] for e in sent] == [first["id"], second["id"]] and not spool.exists()


def test_token_oid_reads_the_operator() -> None:
    import base64
    import json

    payload = base64.urlsafe_b64encode(json.dumps({"oid": "op-9"}).encode()).decode().rstrip("=")
    assert ga.token_oid(f"h.{payload}.s") == "op-9"


def test_groups_come_from_the_reconcilers_outputs_file(tmp_path: Path) -> None:
    outputs = tmp_path / "dev" / "outputs.json"
    outputs.parent.mkdir()
    groups = {"LLM": {"display_name": "RES-AIPLAT-DEV-LLM", "object_id": "g1", "llm_models": ["gpt-5-mini"], "mcp_servers": [], "sso_apps": []}}
    outputs.write_text(json.dumps({"groups": groups}))
    assert ga.load_groups("dev", state_dir=tmp_path) == groups


def test_missing_outputs_file_says_to_refresh_outputs_first(tmp_path: Path) -> None:
    with pytest.raises(ga.AccessError, match="refresh outputs"):
        ga.load_groups("dev", state_dir=tmp_path)


def test_no_groups_in_outputs_is_refused(tmp_path: Path) -> None:
    (tmp_path / "dev").mkdir()
    (tmp_path / "dev" / "outputs.json").write_text(json.dumps({"groups": {}}))
    with pytest.raises(ga.AccessError, match="No access groups"):
        ga.load_groups("dev", state_dir=tmp_path)
