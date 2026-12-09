"""outputs.json from live Entra and APIM (what deploy.sh and the scripts read)."""

from admin_ui.live_outputs import build_live_outputs
from tests.test_engine import World


def test_outputs_come_from_live_entra_and_apim() -> None:
    world = World()
    world.apply()
    out = build_live_outputs(world.ctx().tf, world.platform, world.directory, world.apim)
    assert out["platform_api"]["identifier_uri"] == "api://aiplat-platform-api-dev" and out["platform_api"]["client_id"]
    assert out["gateway_api"]["client_id"] and out["vdi_client_id"]
    groups = out["groups"]
    assert set(groups) == {"LLM", "MCP", "SSO"} and groups["MCP"]["object_id"]
    assert groups["MCP"]["mcp_servers"] == ["echo", "platform-tools"] and groups["LLM"]["llm_models"] == ["gpt-5-mini"]
    assert groups["SSO"]["sso_apps"] == ["ai-platform-poc-dev"]
    assert out["mcp_servers"]["platform-tools"]["backend_url"] == "http://10.20.0.251/mcp/platform-tools"
    assert out["mcp_servers"]["echo"]["group_ids"] == [groups["MCP"]["object_id"]]
    assert out["models"] == {"gpt-5-mini": {"group_ids": [groups["LLM"]["object_id"]]}}
    apps = out["apps"]
    assert apps["aiplat-sample-app-dev"]["kind"] == "background" and apps["ai-platform-poc-dev"]["kind"] == "sso"
    assert apps["aiplat-sample-app-dev"]["client_id"] and "aiplat-platform-api-dev" not in apps
    assert out["kill_switch"] == {"global": "kill-switch-global", "blocklist": "kill-switch-blocklist"}


def test_the_owner_is_read_from_the_notes() -> None:
    from admin_ui.live_outputs import OWNER_NOTE

    note = "Onboarded through the admin UI (sample-app). Owner: first.last@contoso.example. Test app."
    match = OWNER_NOTE.search(note)
    assert match and match.group(1) == "first.last@contoso.example"
