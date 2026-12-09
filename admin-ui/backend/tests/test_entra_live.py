"""Live Entra management: app registrations, enterprise apps, secrets to Key Vault, groups."""

from typing import Any

import pytest

from admin_ui.entra_live import (
    AppRoleSpec,
    AssignmentSpec,
    CreateApp,
    EntraLive,
    ExposeApi,
    GroupSpec,
    Permission,
    Redirects,
    ScopeSpec,
    SecretRequest,
)
from tests.fakes import FakeVault
from tests.test_engine import World as EngineWorld

OWNER = "00000000-0000-0000-0000-0000000000a1"


class World:
    def __init__(self) -> None:
        engine = EngineWorld()
        engine.apply()
        self.directory = engine.directory
        self.vault = FakeVault()
        self.events: list[tuple[str, str, str, str]] = []
        self.live = EntraLive(
            graph=self.directory,
            vault=lambda: self.vault,
            tf=engine.ctx().tf,
            owners=[OWNER],
            audit=lambda kind, target, action, detail, result: self.events.append((kind, target, action, result)),
        )

    def app_id(self, name: str) -> str:
        return next(a["id"] for a in self.directory.apps.values() if a["displayName"] == name)


@pytest.fixture
def world() -> World:
    return World()


def test_lists_the_platforms_apps_with_their_kind(world: World) -> None:
    apps = {a["displayName"]: a["kind"] for a in world.live.apps()}
    assert apps["aiplat-platform-api-dev"] == "platform" and apps["aiplat-sample-app-dev"] == "app"


def test_create_an_app_with_its_enterprise_app_and_owners(world: World) -> None:
    created = world.live.create_app(CreateApp(name="orders-dev", description="Orders"))
    app = world.directory.apps[created["id"]]
    assert "aiplat-admin-ui" in app["tags"] and world.directory.find_sp(app["appId"]) is not None
    assert world.directory.owners("applications", created["id"]) == {OWNER}
    assert world.events[-1][:3] == ("app", "orders-dev", "create")


def test_redirect_uris_are_checked(world: World) -> None:
    oid = world.app_id("ai-platform-poc-dev")
    world.live.set_redirects(oid, Redirects(web=["https://app.contoso.example/cb"], spa=["http://localhost:3000/"]))
    assert world.directory.apps[oid]["spa"] == {"redirectUris": ["http://localhost:3000/"]}
    with pytest.raises(ValueError):
        Redirects(web=["http://evil.example/cb"])


def test_api_permissions_resolve_to_ids(world: World) -> None:
    oid = world.app_id("aiplat-sample-app-dev")
    world.live.set_permissions(
        oid,
        [
            Permission(api="platform", type="Scope", value="llm.invoke"),
            Permission(api="graph", type="Scope", value="User.Read"),
        ],
    )
    access = {r["resourceAppId"]: r["resourceAccess"] for r in world.directory.apps[oid]["requiredResourceAccess"]}
    assert "00000003-0000-0000-c000-000000000000" in access and len(access) == 2
    with pytest.raises(ValueError, match="no scope"):
        world.live.set_permissions(oid, [Permission(api="platform", type="Scope", value="nope")])


def test_admin_consent_grants_the_delegated_scopes(world: World) -> None:
    oid = world.app_id("aiplat-sample-app-dev")
    world.live.set_permissions(oid, [Permission(api="platform", type="Scope", value="mcp.invoke")])
    result = world.live.grant_consent(oid)
    sp = world.directory.find_sp(world.directory.apps[oid]["appId"]) or {}
    assert any(g["scope"] == "mcp.invoke" for g in world.directory.grants(sp["id"]))
    assert result["granted"] == ["aiplat-platform-api-dev: mcp.invoke"]


def test_expose_an_api_and_change_scopes_safely(world: World) -> None:
    oid = world.live.create_app(CreateApp(name="orders-dev"))["id"]
    app_id = world.directory.apps[oid]["appId"]
    world.live.expose_api(
        oid, ExposeApi(identifier_uri=f"api://{app_id}", scopes=[ScopeSpec(value="orders.read", name="Read orders")])
    )
    scopes = world.directory.apps[oid]["api"]["oauth2PermissionScopes"]
    assert [s["value"] for s in scopes] == ["orders.read"] and scopes[0]["isEnabled"]
    world.live.expose_api(oid, ExposeApi(identifier_uri=f"api://{app_id}", scopes=[]))
    assert world.directory.apps[oid]["api"]["oauth2PermissionScopes"] == []


def test_app_roles_are_disabled_before_they_are_removed(world: World) -> None:
    oid = world.live.create_app(CreateApp(name="orders-dev"))["id"]
    world.live.set_app_roles(oid, [AppRoleSpec(value="Orders.Write", name="Write orders")])
    assert world.directory.apps[oid]["appRoles"][0]["isEnabled"]
    world.live.set_app_roles(oid, [])  # the fake refuses removing an enabled role: this must disable first
    assert world.directory.apps[oid]["appRoles"] == []


def test_a_secret_goes_to_key_vault_and_is_never_returned(world: World) -> None:
    oid = world.app_id("aiplat-sample-app-dev")
    result = world.live.create_secret(oid, SecretRequest(display_name="ci", days=30))
    assert "secretText" not in str(result) and result["vault_secret"] == "aiplat-sample-app-dev-client-secret"
    assert world.vault.secrets["aiplat-sample-app-dev-client-secret"].startswith("secret-")
    detail = world.live.app(oid)
    assert [c["displayName"] for c in detail["secrets"]] == ["ci"] and "secretText" not in str(detail)
    world.live.remove_secret(oid, result["key_id"])
    assert world.live.app(oid)["secrets"] == []


def test_a_secret_is_revoked_again_if_key_vault_refuses_it(world: World) -> None:
    oid = world.app_id("aiplat-sample-app-dev")
    world.vault.fail = True
    with pytest.raises(RuntimeError, match="Key Vault"):
        world.live.create_secret(oid, SecretRequest(display_name="ci", days=30))
    assert not world.directory.apps[oid].get("passwordCredentials")


def test_assignments_on_an_enterprise_app(world: World) -> None:
    oid = world.app_id("aiplat-platform-api-dev")
    group = next(g["id"] for g in world.directory.groups.values() if g["displayName"].endswith("-SSO"))
    before = len(world.live.app(oid)["assignments"])
    added = world.live.assign(oid, AssignmentSpec(principal_id=group, role=""))
    assert len(world.live.app(oid)["assignments"]) == before + 1
    world.live.unassign(oid, added["id"])
    assert len(world.live.app(oid)["assignments"]) == before


def test_platform_apps_cannot_be_deleted_but_others_can(world: World) -> None:
    with pytest.raises(ValueError, match="platform"):
        world.live.delete_app(world.app_id("aiplat-platform-api-dev"))
    oid = world.live.create_app(CreateApp(name="orders-dev"))["id"]
    world.live.delete_app(oid)
    assert oid not in world.directory.apps


def test_groups_and_members_live(world: World) -> None:
    world.directory.add_user("asmith@contoso.example")
    created = world.live.create_group(GroupSpec(key="ORDERS", description="Orders team"))
    assert created["displayName"] == "RES-AIPLAT-DEV-ORDERS"
    world.live.add_member(created["id"], "asmith@contoso.example")
    assert [m["userPrincipalName"] for m in world.live.group(created["id"])["members"]] == ["asmith@contoso.example"]
    with pytest.raises(LookupError):
        world.live.add_member(created["id"], "ghost@contoso.example")
    user = world.directory.users["asmith@contoso.example"]["id"]
    world.live.remove_member(created["id"], user)
    world.live.delete_group(created["id"])
    assert created["id"] not in world.directory.groups


def test_writes_are_refused_where_two_step_approval_is_required(world: World) -> None:
    world.live.read_only = "This environment requires two-step approval"
    with pytest.raises(PermissionError):
        world.live.create_app(CreateApp(name="orders-dev"))


def test_every_write_is_audited(world: World) -> None:
    world.live.create_group(GroupSpec(key="ORDERS", description="d"))
    kinds: list[Any] = [e[0] for e in world.events]
    assert kinds == ["group"]


def test_only_managed_apps_are_reachable(world: World) -> None:
    other = world.directory.create_app({"displayName": "someone-elses-app"})
    with pytest.raises(LookupError, match="managed"):
        world.live.app(other["id"])
    with pytest.raises(LookupError, match="managed"):
        world.live.set_redirects(other["id"], Redirects(web=["https://app.contoso.example/cb"]))


def test_removing_an_owner_clears_the_enterprise_app_too(world: World) -> None:
    created = world.live.create_app(CreateApp(name="orders-dev", description="Orders"))
    sp = world.directory.find_sp(created["appId"])
    assert sp is not None
    second = next(u for u in world.directory.users.values() if u["id"] != OWNER)
    world.live.add_owner(created["id"], second["userPrincipalName"])
    world.live.remove_owner(created["id"], second["id"])
    assert world.directory.owners("applications", created["id"]) == {OWNER}
    assert world.directory.owners("servicePrincipals", sp["id"]) == {OWNER}
    with pytest.raises(ValueError, match="at least one owner"):
        world.live.remove_owner(created["id"], OWNER)


def test_permission_options_list_what_apps_may_ask_for(world: World) -> None:
    options = world.live.permission_options()
    assert "llm.invoke" in options["platform"]["Scope"]
    assert "User.Read" in options["graph"]["Scope"] and options["graph"]["Role"] == []
    assert all(value.startswith(("LLM.", "MCP.")) for value in options["platform"]["Role"])
