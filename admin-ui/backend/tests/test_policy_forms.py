"""Structured policies: forms render to XML from fixed templates and round-trip through a marker."""

import defusedxml.ElementTree as ET
import pytest

from admin_ui.config import PlatformConfig
from admin_ui.inputs import TfInputs
from admin_ui.policy_forms import FormContext, PolicyForm, parse_policy, render_form
from admin_ui.policy_guard import check_policy
from admin_ui.render import llm_policy, mcp_policy
from tests.factories import platform_dict, reconciler_dict

TF = TfInputs.model_validate({**reconciler_dict(), "deployments": ["gpt-5-mini"]})
PLATFORM = PlatformConfig.model_validate(platform_dict())
CLIENT = "00000000-0000-0000-0000-0000000000c1"
CTX = FormContext(TF, PLATFORM, CLIENT)
G1, G2 = "00000000-0000-0000-0000-000000000011", "00000000-0000-0000-0000-000000000022"


def form(**data: object) -> PolicyForm:
    return PolicyForm.model_validate(data)


def test_an_mcp_form_renders_the_platform_template_and_round_trips() -> None:
    f = form(template="mcp", mcp={"group_ids": [G1], "calls_per_minute": 30})
    xml = render_form(f, "mcp-echo", CTX)
    ET.fromstring(xml)
    assert "MCP.Invoke.echo" in xml and G1 in xml and 'calls="30"' in xml
    assert parse_policy(xml, "mcp-echo") == ("mcp", f)


def test_an_llm_form_round_trips() -> None:
    f = form(template="llm", llm={"model_groups": {"gpt-5-mini": [G1, G2]}, "tokens_per_minute": 500})
    xml = render_form(f, "llm", CTX)
    assert f";gpt-5-mini|{G1};gpt-5-mini|{G2};" in xml and 'tokens-per-minute="500"' in xml
    assert parse_policy(xml, "llm") == ("llm", f)


def test_a_custom_policy_has_each_chosen_setting() -> None:
    f = form(
        template="custom",
        custom={
            "auth": "entra",
            "required_scope": "llm.invoke",
            "rate_limit": {"calls": 100, "period": 60},
            "quota": {"calls": 10000, "period": 86400},
            "ip_allow": ["10.20.0.0/24", "203.0.113.7"],
            "cors_origins": ["https://app.contoso.example"],
            "set_headers": {"x-platform": "dev--1 <b>"},
            "kill_switch": True,
        },
    )
    xml = render_form(f, "orders", CTX)
    root = ET.fromstring(xml)
    inbound = root.find("inbound")
    assert inbound is not None
    tags = [child.tag for child in inbound]
    assert tags[:2] == ["base", "choose"] and "ip-filter" in tags and "cors" in tags
    assert "validate-azure-ad-token" in tags and "rate-limit-by-key" in tags and "quota-by-key" in tags
    assert root.find(".//address-range") is not None and root.find(".//claim").get("name") == "scp"
    assert parse_policy(xml, "orders") == ("custom", f)
    check_policy(xml, root="policies", approved=[], fragments=set())


def test_an_open_custom_policy_is_minimal() -> None:
    xml = render_form(form(template="custom", custom={"auth": "none", "kill_switch": False}), "open", CTX)
    inbound = ET.fromstring(xml).find("inbound")
    assert inbound is not None and [c.tag for c in inbound] == ["base"]


@pytest.mark.parametrize(
    "custom",
    [
        {"ip_allow": ["not-an-ip"]},
        {"cors_origins": ["javascript:alert(1)"]},
        {"set_headers": {"bad header": "x"}},
        {"required_scope": "a b"},
        {"required_scope": "x", "required_role": "y"},
        {"rate_limit": {"calls": 0, "period": 60}},
    ],
)
def test_invalid_custom_settings_are_refused(custom: dict[str, object]) -> None:
    with pytest.raises(ValueError):
        form(template="custom", custom=custom)


def test_the_form_must_match_the_template() -> None:
    with pytest.raises(ValueError):
        form(template="mcp", llm={"model_groups": {}, "tokens_per_minute": 1})


def test_policies_made_before_the_portal_are_recognised() -> None:
    mcp = mcp_policy(TF, PLATFORM, "echo", platform_api_client_id=CLIENT, group_ids=[G2, G1])
    assert parse_policy(mcp, "mcp-echo") == (
        "mcp",
        form(template="mcp", mcp={"group_ids": [G1, G2], "calls_per_minute": 60}),
    )
    llm = llm_policy(TF, PLATFORM, platform_api_client_id=CLIENT, grants=f";gpt-5-mini|{G1};")
    assert parse_policy(llm, "llm") == (
        "llm",
        form(template="llm", llm={"model_groups": {"gpt-5-mini": [G1]}, "tokens_per_minute": 1000}),
    )


def test_anything_else_is_xml_only() -> None:
    assert parse_policy("<policies><inbound><base /></inbound></policies>", "x") == ("xml", None)
    assert parse_policy(None, "x") == ("none", None)
