"""Policies rendered from the fixed templates: values from config and Terraform only, never from a browser."""

import defusedxml.ElementTree as ET
import pytest

from admin_ui.config import PlatformConfig
from admin_ui.inputs import TfInputs
from admin_ui.render import (
    TemplateError,
    edge_fragment,
    llm_policy,
    mcp_policy,
    model_grants,
    policy_digest,
    render_tftpl,
)
from tests.factories import platform_dict, reconciler_dict

TF = TfInputs.model_validate({**reconciler_dict(), "deployments": ["gpt-5-mini"]})
PLATFORM = PlatformConfig.model_validate(platform_dict())
FORWARDER = "00000000-0000-0000-0000-0000000000c1"


def test_render_interpolates_and_trims_directives() -> None:
    text = "a=${a}\n%{ if b ~}\nyes\n%{ else ~}\nno\n%{ endif ~}\nend"
    assert render_tftpl(text, {"a": "1", "b": True}) == "a=1\nyes\nend"
    assert render_tftpl(text, {"a": "1", "b": False}) == "a=1\nno\nend"


def test_bools_and_ints_render_like_terraform() -> None:
    assert render_tftpl("${x} ${n}", {"x": False, "n": 60}) == "false 60"


def test_an_unknown_variable_is_an_error() -> None:
    with pytest.raises(TemplateError, match="missing"):
        render_tftpl("${missing}", {})


@pytest.mark.parametrize("value", ['x"y', "a<b", "a&b", "a'b", "a\nb", "a{b"])
def test_values_that_could_break_out_of_xml_or_csharp_are_refused(value: str) -> None:
    with pytest.raises(TemplateError, match="unsafe"):
        render_tftpl("${v}", {"v": value})


def test_mcp_policy_checks_the_servers_role_groups_and_exchanges_the_token() -> None:
    xml = mcp_policy(TF, PLATFORM, "platform-tools", platform_api_client_id=FORWARDER, group_ids=["g1", "g2"])
    ET.fromstring(xml)
    assert "MCP.Invoke.platform-tools" in xml
    assert "&quot;g1,g2&quot;.Split(',')" in xml
    assert 'backend-id="mcp-platform-tools"' in xml
    assert "api://aiplat-mcp-gateway-dev/.default" in xml
    assert TF.apim.token_exchange_identity.client_id in xml
    assert 'fragment-id="aiplat-edge-event"' in xml
    assert "{{kill-switch-global}}" in xml


def test_llm_policy_carries_model_grants_and_goes_through_the_gateway() -> None:
    grants = model_grants({"gpt-5-mini": ["g1"], "a-model": ["g2", "g3"]})
    assert grants == ";a-model|g2;a-model|g3;gpt-5-mini|g1;"
    xml = llm_policy(TF, PLATFORM, platform_api_client_id=FORWARDER, grants=grants)
    ET.fromstring(xml)
    assert grants in xml and 'backend-id="openai"' in xml
    assert "api://aiplat-mcp-gateway-dev/.default" in xml


def test_llm_policy_without_a_gateway_calls_openai_with_apims_identity() -> None:
    tf = TfInputs.model_validate({**reconciler_dict(), "mcp_gateway_url": None, "deployments": []})
    xml = llm_policy(tf, PLATFORM, platform_api_client_id=FORWARDER, grants=";")
    ET.fromstring(xml)
    assert "https://cognitiveservices.azure.com" in xml


def test_edge_fragment_logs_to_both_audit_loggers_with_the_environment() -> None:
    xml = edge_fragment(TF, PLATFORM)
    ET.fromstring(xml)
    assert 'logger-id="mcp-audit"' in xml and 'logger-id="llm-audit"' in xml
    assert "/aiplat/dev/apim" in xml and "var logUpn = true;" in xml


def test_policy_digest_is_stable_and_whitespace_insensitive() -> None:
    assert policy_digest("<a>\n  <b/>\n</a>") == policy_digest("<a><b/></a>")
    assert policy_digest("<a/>") != policy_digest("<b/>")


def test_the_stamp_goes_inside_the_root_element_after_leading_comments() -> None:
    from admin_ui.apim_phases import stamp, stamped_digest

    xml = "<!--\n  a comment with <model> and -> arrows\n-->\n<policies>\n  <inbound />\n</policies>"
    stamped = stamp(xml)
    ET.fromstring(stamped)
    assert stamped.startswith(xml.split("<policies>")[0] + "<policies>\n  <!-- admin-ui sha256=")
    assert stamped_digest(stamped) == policy_digest(xml)


def test_real_policies_stay_valid_xml_when_stamped() -> None:
    from admin_ui.apim_phases import stamp

    for xml in (
        llm_policy(TF, PLATFORM, platform_api_client_id=FORWARDER, grants=";"),
        mcp_policy(TF, PLATFORM, "echo", platform_api_client_id=FORWARDER, group_ids=["g1"]),
        edge_fragment(TF, PLATFORM),
    ):
        stamped = stamp(xml)
        ET.fromstring(stamped)
        assert "--" not in stamped.split("admin-ui sha256=")[1].split("-->")[0]
