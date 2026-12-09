"""Live APIM management: every write is validated, guarded and audited; nothing goes through Plan/Apply."""

from typing import Any

import pytest

from admin_ui.apim_live import ApiBody, ApimLive, BackendBody, NamedValueBody, OperationBody, PolicyBody, PolicyScope
from admin_ui.config import PlatformConfig
from admin_ui.inputs import TfInputs
from admin_ui.policy_forms import FormContext
from admin_ui.policy_guard import PolicyRejected
from tests.factories import platform_dict, reconciler_dict
from tests.fakes import FakeApim

TF = TfInputs.model_validate({**reconciler_dict(), "deployments": ["gpt-5-mini"]})
PLATFORM = PlatformConfig.model_validate(platform_dict())
CLIENT = "00000000-0000-0000-0000-0000000000c1"
G1 = "00000000-0000-0000-0000-000000000011"


class World:
    def __init__(self) -> None:
        self.apim = FakeApim()
        self.events: list[tuple[str, str, str, str]] = []
        self.live = ApimLive(
            apim=self.apim,
            context=lambda: FormContext(TF, PLATFORM, CLIENT),
            approved=lambda: ["http://10.20.0.250", "http://10.20.0.251"],
            audit=lambda kind, target, action, detail, result: self.events.append((kind, target, action, result)),
        )
        self.apim.put("policyFragments/aiplat-edge-event", {"format": "rawxml", "value": "<fragment/>"})

    def api(self, name: str = "orders", path: str = "shop/orders") -> None:
        self.live.put_api(name, ApiBody(displayName="Orders", path=path))


@pytest.fixture
def world() -> World:
    return World()


def custom(**settings: Any) -> PolicyBody:
    return PolicyBody.model_validate({"form": {"template": "custom", "custom": settings}})


def test_an_api_gets_its_operations_and_a_policy(world: World) -> None:
    world.api()
    world.live.put_operation(
        "orders", "list", OperationBody(displayName="List", method="GET", urlTemplate="/orders/{id}")
    )
    world.live.put_policy(PolicyScope(api="orders"), custom(auth="none", rate_limit={"calls": 5, "period": 60}))
    detail = world.live.api_detail("orders")
    assert detail["api"]["path"] == "shop/orders"
    assert [o["name"] for o in detail["operations"]] == ["list"]
    assert detail["operations"][0]["properties"]["templateParameters"] == [
        {"name": "id", "type": "string", "required": True}
    ]
    assert detail["policy"]["mode"] == "custom" and 'calls="5"' in detail["policy"]["xml"]
    assert [e[:3] for e in world.events] == [
        ("apim_route", "apis/orders", "update"),
        ("apim_policy", "apis/orders/policies/policy", "update"),  # the safe default of a new API
        ("apim_operation", "apis/orders/operations/list", "update"),
        ("apim_policy", "apis/orders/policies/policy", "update"),
    ]


def test_a_new_api_is_closed_until_its_policy_says_otherwise(world: World) -> None:
    world.api()
    policy = world.live.get_policy(PolicyScope(api="orders"))
    assert policy["mode"] == "custom" and policy["form"]["custom"]["auth"] == "entra"


def test_no_operation_on_an_api_without_a_policy(world: World) -> None:
    world.api()
    world.live.delete_policy(PolicyScope(api="orders"))
    with pytest.raises(ValueError, match="policy first"):
        world.live.put_operation("orders", "list", OperationBody(displayName="List", method="GET", urlTemplate="/x"))


@pytest.mark.parametrize("path", ["/leading", "a b", "x" * 200, "../up"])
def test_api_paths_are_checked(world: World, path: str) -> None:
    with pytest.raises(ValueError):
        world.api(path=path)


def test_xml_policies_are_guarded_and_nothing_is_written_when_refused(world: World) -> None:
    world.api()
    evil = '<policies><inbound><set-backend-service base-url="https://evil.example" /></inbound></policies>'
    before = world.apim.policy_xml["apis/orders/policies/policy"]
    with pytest.raises(PolicyRejected, match=r"evil\.example"):
        world.live.put_policy(PolicyScope(api="orders"), PolicyBody(xml=evil))
    assert world.apim.policy_xml["apis/orders/policies/policy"] == before
    assert world.events[-1][3] == "failure"


def test_preview_shows_current_and_new_without_writing(world: World) -> None:
    world.api()
    before = world.apim.policy_xml["apis/orders/policies/policy"]
    preview = world.live.preview_policy(PolicyScope(api="orders"), custom(auth="none", kill_switch=False))
    assert preview["current"] == before and "validate-azure-ad-token" not in preview["proposed"]
    assert world.apim.policy_xml["apis/orders/policies/policy"] == before


def test_the_platform_mcp_template_is_a_form_on_its_api(world: World) -> None:
    world.api("mcp-echo", "ai/mcp/echo")
    body = PolicyBody.model_validate({"form": {"template": "mcp", "mcp": {"group_ids": [G1], "calls_per_minute": 20}}})
    world.live.put_policy(PolicyScope(api="mcp-echo"), body)
    policy = world.live.get_policy(PolicyScope(api="mcp-echo"))
    assert policy["mode"] == "mcp" and policy["form"]["mcp"]["group_ids"] == [G1]


def test_mcp_and_llm_templates_only_fit_an_api(world: World) -> None:
    body = PolicyBody.model_validate({"form": {"template": "llm", "llm": {"model_groups": {}, "tokens_per_minute": 1}}})
    with pytest.raises(ValueError, match="API"):
        world.live.put_policy(PolicyScope(), body)


def test_global_and_operation_scopes(world: World) -> None:
    world.api()
    world.live.put_operation("orders", "get", OperationBody(displayName="Get", method="GET", urlTemplate="/x"))
    world.live.put_policy(PolicyScope(), custom(auth="none", ip_allow=["10.0.0.0/8"]))
    world.live.put_policy(PolicyScope(api="orders", operation="get"), custom(auth="none", kill_switch=False))
    assert "policies/policy" in world.apim.policy_xml
    assert "apis/orders/operations/get/policies/policy" in world.apim.policy_xml
    world.live.delete_policy(PolicyScope(api="orders", operation="get"))
    assert "apis/orders/operations/get/policies/policy" not in world.apim.policy_xml


def test_backends_only_on_approved_hosts(world: World) -> None:
    world.live.put_backend("mcp-x", BackendBody(url="http://10.20.0.251/mcp/x"))
    with pytest.raises(ValueError, match="approved"):
        world.live.put_backend("evil", BackendBody(url="http://169.254.169.254/metadata"))
    assert "backends/evil" not in world.apim.objects


def test_named_values_never_return_secret_values(world: World) -> None:
    world.live.put_named_value("kill-switch-global", NamedValueBody(value="true"))
    world.apim.objects["namedValues/db"] = {
        "name": "db",
        "properties": {"displayName": "db", "secret": True, "value": "s3cret"},
    }
    listed = {n["name"]: n for n in world.live.overview()["named_values"]}
    assert listed["kill-switch-global"]["value"] == "true"
    assert listed["db"]["value"] is None and listed["db"]["secret"] is True
    with pytest.raises(ValueError, match="secret"):
        world.live.put_named_value("db", NamedValueBody(value="x"))


def test_fragments_are_guarded_too(world: World) -> None:
    world.live.put_fragment(
        "headers",
        PolicyBody(
            xml='<fragment><set-header name="x" exists-action="override"><value>1</value></set-header></fragment>'
        ),
    )
    with pytest.raises(PolicyRejected, match="root"):
        world.live.put_fragment("bad", PolicyBody(xml="<policies />"))


def test_deleting_an_api_is_audited(world: World) -> None:
    world.api()
    world.live.delete_api("orders")
    assert "apis/orders" not in world.apim.objects and world.events[-1][:3] == ("apim_route", "apis/orders", "delete")


def test_an_api_policy_cannot_be_removed_while_operations_exist(world: World) -> None:
    world.api()
    world.live.put_operation("orders", "list", OperationBody(displayName="List", method="GET", urlTemplate="/x"))
    with pytest.raises(ValueError, match="operations first"):
        world.live.delete_policy(PolicyScope(api="orders"))
    assert "apis/orders/policies/policy" in world.apim.policy_xml


def test_writes_are_refused_where_two_step_approval_is_required(world: World) -> None:
    world.live.read_only = "This environment requires two-step approval"
    with pytest.raises(PermissionError, match="two-step"):
        world.api()
    assert world.apim.get("apis/orders") is None


def test_preview_warns_about_open_policies(world: World) -> None:
    world.api()
    preview = world.live.preview_policy(PolicyScope(api="orders"), custom(auth="none", kill_switch=False))
    assert any("token" in w for w in preview["warnings"]) and any("kill switch" in w for w in preview["warnings"])
    closed = world.live.preview_policy(PolicyScope(api="orders"), custom(auth="entra", kill_switch=True))
    assert closed["warnings"] == []
