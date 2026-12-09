"""Plan and apply against in-memory Entra and APIM."""

from collections.abc import Callable
from typing import Any

import pytest

from admin_ui import desired as d
from admin_ui.config import AccessConfig, ConfigError, PlatformConfig
from admin_ui.engine import ApplyError, Change, Ctx, apply, fingerprint, plan
from admin_ui.inputs import TfInputs
from admin_ui.reconcile import PHASES
from tests.factories import OWNER, access_dict, platform_dict, reconciler_dict
from tests.fakes import FakeApim, FakeDirectory

TF = TfInputs.model_validate({**reconciler_dict(), "deployments": ["gpt-5-mini"]})


class World:
    def __init__(self) -> None:
        self.directory = FakeDirectory()
        self.directory.add_user("jdoe@contoso.example")
        self.apim = FakeApim()
        self.access = AccessConfig.model_validate(access_dict())
        self.platform = PlatformConfig.model_validate(platform_dict())
        self.events: list[tuple[str, str, str, str]] = []

    def ctx(self) -> Ctx:
        return Ctx(TF, self.platform, self.access, self.directory, self.apim)

    def plan(self) -> list[Change]:
        return plan(self.ctx(), PHASES).changes

    def apply(self, confirm_deletes: bool = False) -> list[Change]:
        expected = plan(self.ctx(), PHASES).fingerprint
        return apply(self.ctx, PHASES, expected, confirm_deletes, self.listen)

    def listen(self, change: Change, result: str, message: str) -> None:
        self.events.append((change.kind, change.target, change.action, result))

    def edit(self, change: Callable[[dict[str, Any]], None]) -> None:
        data = self.access.model_dump(mode="json")
        change(data)
        self.access = AccessConfig.model_validate(data)


def kinds(changes: list[Change], action: str) -> set[str]:
    return {c.kind for c in changes if c.action == action}


@pytest.fixture
def world() -> World:
    return World()


def test_a_fresh_environment_plans_only_creations(world: World) -> None:
    changes = world.plan()
    assert {c.action for c in changes} <= {"create", "update"}
    assert {"app", "service_principal", "group", "app_role_assignment", "delegated_grant", "group_member"} <= kinds(
        changes, "create"
    )
    assert {"apim_route", "apim_policy", "apim_operation", "apim_backend", "apim_logger"} <= kinds(changes, "create")
    assert world.directory.calls == [] and world.apim.calls == []


def test_apply_builds_everything_and_a_second_plan_is_empty(world: World) -> None:
    world.apply()
    assert world.plan() == []
    directory = world.directory
    platform = directory.find_app("aiplat-platform-api-dev")
    assert platform is not None
    roles = {r["value"]: r["isEnabled"] for r in platform["appRoles"]}
    assert roles == {"LLM.Invoke.gpt-5-mini": True, "MCP.Invoke.echo": True, "MCP.Invoke.platform-tools": True}
    assert {g["displayName"] for g in directory.groups.values()} == {
        "RES-AIPLAT-DEV-LLM",
        "RES-AIPLAT-DEV-MCP",
    }
    poc = directory.find_app("ai-platform-poc-dev")
    assert poc is not None
    sso_frontend = directory.find_sp(poc["appId"])
    assert sso_frontend is not None and sso_frontend["appRoleAssignmentRequired"] is False
    assert directory.assignments(sso_frontend["id"]) == []
    assert set(world.apim.policy_xml) == {
        "policyFragments/aiplat-edge-event",
        "apis/llm/policies/policy",
        "apis/mcp-echo/policies/policy",
        "apis/mcp-platform-tools/policies/policy",
    }
    assert ("app", "aiplat-platform-api-dev", "create", "success") in world.events


def test_policies_carry_the_real_group_and_client_ids(world: World) -> None:
    world.apply()
    platform = world.directory.find_app("aiplat-platform-api-dev") or {}
    mcp = next(g for g in world.directory.groups.values() if g["displayName"] == "RES-AIPLAT-DEV-MCP")
    xml = world.apim.policy_xml["apis/mcp-echo/policies/policy"]
    assert mcp["id"] in xml and platform["appId"] in xml and "new:" not in xml


def test_assignments_and_grants_follow_the_config(world: World) -> None:
    world.apply()
    directory = world.directory
    platform_sp = directory.find_sp((directory.find_app("aiplat-platform-api-dev") or {})["appId"]) or {}
    app_sp = directory.find_sp((directory.find_app("aiplat-sample-app-dev") or {})["appId"]) or {}
    assigned = {(a["principalId"], a["appRoleId"]) for a in directory.assignments(platform_sp["id"])}
    role = d.object_id(TF.entra_names.platform_api_uri, "role", "MCP.Invoke.platform-tools")
    assert (app_sp["id"], role) in assigned
    assert (OWNER, d.DEFAULT_ROLE) in assigned
    sso_sp = directory.find_sp((directory.find_app("ai-platform-poc-dev") or {})["appId"]) or {}
    assert directory.grants(sso_sp["id"])[0]["scope"] == "llm.invoke mcp.invoke"


def test_removing_a_server_needs_confirmation_then_removes_role_route_and_assignments(world: World) -> None:
    world.apply()

    def drop_echo(data: dict[str, Any]) -> None:
        del data["mcp_servers"]["echo"]
        for app in data["apps"].values():
            app["mcp_servers"] = [s for s in app["mcp_servers"] if s != "echo"]

    world.edit(drop_echo)
    changes = world.plan()
    deleted = {(c.kind, c.target) for c in changes if c.action == "delete"}
    assert ("apim_route", "apis/mcp-echo") in deleted and ("apim_backend", "backends/mcp-echo") in deleted
    assert ("app_role", "aiplat-platform-api-dev MCP.Invoke.echo") in deleted
    with pytest.raises(ApplyError, match="confirm deletes"):
        world.apply()
    world.apply(confirm_deletes=True)
    assert "apis/mcp-echo" not in world.apim.objects
    platform = world.directory.find_app("aiplat-platform-api-dev") or {}
    assert "MCP.Invoke.echo" not in {r["value"] for r in platform["appRoles"]}
    assert world.plan() == []


def test_a_new_group_member_and_a_removed_one(world: World) -> None:
    world.apply()
    world.directory.add_user("asmith@contoso.example")
    world.edit(lambda data: data["groups"]["LLM"].update(members=["asmith@contoso.example"]))
    changes = world.plan()
    assert {(c.action, c.kind) for c in changes} == {("create", "group_member"), ("delete", "group_member")}
    world.apply(confirm_deletes=True)
    assert world.plan() == []


def test_an_unknown_member_stops_the_plan(world: World) -> None:
    world.edit(lambda data: data["groups"]["LLM"].update(members=["ghost@contoso.example"]))
    with pytest.raises(ConfigError, match="ghost"):
        world.plan()


def test_the_plan_must_not_change_between_review_and_apply(world: World) -> None:
    expected = plan(world.ctx(), PHASES).fingerprint
    world.edit(lambda data: data["models"]["gpt-5-mini"].update(groups=[]))
    with pytest.raises(ApplyError, match="plan changed"):
        apply(world.ctx, PHASES, expected, False, world.listen)


def test_a_failed_step_rolls_back_what_this_run_created(world: World) -> None:
    world.apim.fail_on_path = "apis/mcp-platform-tools/policies/policy"
    with pytest.raises(ApplyError, match="mcp-platform-tools"):
        world.apply()
    assert world.directory.apps == {} and world.directory.groups == {}
    assert "apis/mcp-echo" not in world.apim.objects
    assert any(e[3] == "failure" for e in world.events)
    assert ("apim_route", "apis/mcp-echo", "delete", "success") in world.events


def test_kill_switch_values_belong_to_operators(world: World) -> None:
    world.apply()
    world.apim.objects["namedValues/kill-switch-global"]["properties"]["value"] = "true"
    assert world.plan() == []


def test_a_hand_edited_policy_is_put_back(world: World) -> None:
    world.apply()
    world.apim.policy_xml["apis/llm/policies/policy"] = "<policies><inbound/></policies>"
    changes = world.plan()
    assert [(c.kind, c.target, c.action) for c in changes] == [("apim_policy", "apis/llm/policies/policy", "update")]


def test_an_app_with_its_own_registration_must_exist(world: World) -> None:
    def bring_own(data: dict[str, Any]) -> None:
        app = data["apps"]["sample-app"]
        app.pop("create_registration")
        app["client_id"] = "00000000-0000-0000-0000-00000000ffff"

    world.edit(bring_own)
    with pytest.raises(ConfigError, match="no application registration"):
        world.plan()


def test_the_fingerprint_binds_the_payload_not_only_the_targets() -> None:
    one = Change("apim_policy", "apis/llm/policies/policy", "update", "policy", digest="a" * 64)
    two = Change("apim_policy", "apis/llm/policies/policy", "update", "policy", digest="b" * 64)
    assert one.view() == two.view()
    assert fingerprint([one]) != fingerprint([two]) and len(fingerprint([one])) == 64


def test_policy_and_body_changes_carry_a_digest_of_their_content(world: World) -> None:
    world.apply()
    world.edit(lambda data: data["models"]["gpt-5-mini"].update(groups=["MCP"]))
    changes = world.plan()
    policy = next(c for c in changes if c.target == "apis/llm/policies/policy")
    group = next(c for c in changes if c.kind == "group" and c.action == "update")
    assert len(policy.digest) == 64 and len(group.digest) == 64


def test_group_owners_are_part_of_the_fingerprint(world: World) -> None:
    before = plan(world.ctx(), PHASES).fingerprint
    world.platform = PlatformConfig.model_validate(
        {**platform_dict(), "owners": ["00000000-0000-0000-0000-0000000000a9"]}
    )
    assert plan(world.ctx(), PHASES).fingerprint != before
