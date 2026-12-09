"""Config files: shape, names, references and the backend allowlist."""

from pathlib import Path

import pytest

from admin_ui.config import (
    AccessConfig,
    ConfigError,
    PlatformConfig,
    check_references,
    load_access,
    load_platform,
    save_access,
)
from tests.factories import access_dict, platform_dict

GATEWAY = "http://10.20.0.251"
MODELS = frozenset({"gpt-5-mini"})


def access(**changes: object) -> AccessConfig:
    return AccessConfig.model_validate({**access_dict(), **changes})


def platform(**changes: object) -> PlatformConfig:
    return PlatformConfig.model_validate({**platform_dict(), **changes})


def test_the_example_files_are_valid() -> None:
    root = Path(__file__).resolve().parents[2] / "config.example" / "dev"
    cfg = load_access(root / "access.yaml")
    check_references(cfg, load_platform(root / "platform.yaml"), MODELS)
    assert set(cfg.groups) == {"LLM", "MCP"}


@pytest.mark.parametrize("name", ["bad name", "x" * 65, "", "a/b", "tools;rm"])
def test_server_names_follow_the_name_rule(name: str) -> None:
    with pytest.raises(ValueError):
        access(mcp_servers={name: {"backend": "mcp-gateway", "groups": []}})


@pytest.mark.parametrize("key", ["llm", "1LLM", "L", "A" * 32, "MCP_X"])
def test_group_keys_are_upper_case(key: str) -> None:
    with pytest.raises(ValueError):
        access(groups={key: {"description": "d"}})


def test_unknown_fields_are_refused() -> None:
    with pytest.raises(ValueError):
        access(extra_thing=1)


def test_a_group_reference_must_exist() -> None:
    cfg = access(models={"gpt-5-mini": {"groups": ["NOPE"]}})
    with pytest.raises(ConfigError, match="NOPE"):
        check_references(cfg, platform(), MODELS)


def test_a_model_must_be_a_procured_deployment() -> None:
    cfg = access(models={"gpt-9": {"groups": ["LLM"]}})
    with pytest.raises(ConfigError, match="gpt-9"):
        check_references(cfg, platform(), MODELS)


def test_an_app_may_only_ask_for_offered_servers_and_models() -> None:
    apps = access_dict()["apps"]
    app = {**apps["sample-app"], "mcp_servers": ["github"]}
    with pytest.raises(ConfigError, match="github"):
        check_references(access(apps={"sample-app": app}), platform(), MODELS)


@pytest.mark.parametrize(
    "backend",
    ["http://10.20.0.99", "http://10.20.0.250/evil", "http://10.20.0.250:8080", "https://10.20.0.250", "file:///etc"],
)
def test_backends_outside_the_allowlist_are_refused(backend: str) -> None:
    cfg = access(mcp_servers={"echo": {"backend": backend, "groups": []}})
    with pytest.raises(ConfigError, match="approved_mcp_backends"):
        check_references(cfg, platform(), MODELS)


def test_an_approved_backend_passes() -> None:
    servers = {**access_dict()["mcp_servers"], "echo": {"backend": "http://10.20.0.250", "groups": []}}
    check_references(access(mcp_servers=servers), platform(), MODELS)


@pytest.mark.parametrize("entry", ["http://10.20.0.250/path", "ftp://x", "http://", "10.20.0.250"])
def test_the_allowlist_holds_origins_only(entry: str) -> None:
    with pytest.raises(ValueError):
        platform(approved_mcp_backends=[entry])


def test_an_app_has_either_a_registration_or_a_client_id() -> None:
    app = {**access_dict()["apps"]["sample-app"], "client_id": "00000000-0000-0000-0000-000000000001"}
    with pytest.raises(ValueError, match="exactly one"):
        access(apps={"sample-app": app})


def test_sign_in_groups_are_gone() -> None:
    """Any tenant user may sign in to an SSO frontend; APIM checks the user's groups."""
    app = {**access_dict()["apps"]["ai-platform-poc"], "sso_groups": ["LLM"]}
    with pytest.raises(ValueError, match="sso_groups"):
        access(apps={"ai-platform-poc": app})


@pytest.mark.parametrize("uri", ["http://example.com/cb", "javascript:alert(1)"])
def test_sso_redirects_are_https_or_localhost(uri: str) -> None:
    app = {**access_dict()["apps"]["ai-platform-poc"], "sso_redirect_uris": [uri]}
    with pytest.raises(ValueError):
        access(apps={"ai-platform-poc": app})


@pytest.mark.parametrize("member", ["not an email", "a@b", "<script>"])
def test_members_are_upns_or_object_ids(member: str) -> None:
    with pytest.raises(ValueError):
        access(groups={"LLM": {"description": "d", "members": [member]}})


def test_save_then_load_round_trips(tmp_path: Path) -> None:
    path = tmp_path / "access.yaml"
    cfg = access()
    save_access(path, cfg)
    assert load_access(path) == cfg
    assert path.stat().st_mode & 0o077 == 0
