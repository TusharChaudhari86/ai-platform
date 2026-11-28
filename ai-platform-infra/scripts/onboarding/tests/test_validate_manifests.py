"""Tests for validate_manifests.py. Run: pytest scripts/onboarding/tests"""
from __future__ import annotations

import json
import shutil
import subprocess
import sys
from pathlib import Path
from typing import Any

import pytest
import yaml

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import validate_manifests as vm  # noqa: E402

EXAMPLES = Path(__file__).resolve().parents[1] / "examples"


def app(key: str = "chat-app", **overrides: Any) -> dict[str, Any]:
    data: dict[str, Any] = {
        "app_key": key,
        "owner_group_id": "00000000-0000-0000-0000-0000000000a1",
        "client_id": "00000000-0000-0000-0000-0000000000c1",
        "token_type": "delegated",
        "access": {"llm": "standard", "mcp": True},
        "mcp_servers": ["vendor"],
        "enabled": True,
    }
    data.update(overrides)
    return data


def server(name: str = "vendor", **overrides: Any) -> dict[str, Any]:
    data: dict[str, Any] = {
        "name": name,
        "url": "https://mcp.example.invalid/mcp",
        "location": "external",
        "credential": {"type": "vendor_token", "secret_name": "mcp-vendor"},
        "entitlement_role_display_name": "MCP Vendor User",
        "tools": [{"name": "search", "class": "read"}],
        "data_class": "internal",
    }
    data.update(overrides)
    return data


def obo_server(name: str = "docs") -> dict[str, Any]:
    data = server(name, credential={
        "type": "on_behalf_of",
        "api_client_id": "00000000-0000-0000-0000-0000000000d1",
        "scopes": ["read.all"],
    })
    del data["entitlement_role_display_name"]
    return data


def write(root: Path, kind: str, stem: str, data: Any, env: str = "dev", suffix: str = ".yaml") -> Path:
    path = root / kind / env / f"{stem}{suffix}"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(data if isinstance(data, str) else yaml.safe_dump(data), encoding="utf-8")
    return path


def repo(tmp_path: Path, apps: list[dict[str, Any]], servers: list[dict[str, Any]]) -> Path:
    for a in apps:
        write(tmp_path, "apps", a["app_key"], a)
    for s in servers:
        write(tmp_path, "servers", s["name"], s)
    return tmp_path


def issues_for(root: Path, env: str = "dev") -> list[str]:
    return [str(i) for i in vm.validate_env(root, env)[2]]


def single(root: Path) -> str:
    found = issues_for(root)
    assert len(found) == 1, found
    return found[0]


# --- examples and happy path ------------------------------------------------


def test_examples_are_valid() -> None:
    assert issues_for(EXAMPLES) == []


def test_examples_cli_exit_zero(capsys: pytest.CaptureFixture[str]) -> None:
    assert vm.main(["--env", "dev", "--root", str(EXAMPLES)]) == 0
    assert "VALID." in capsys.readouterr().out


def test_minimal_valid_repo(tmp_path: Path) -> None:
    assert issues_for(repo(tmp_path, [app()], [server()])) == []


def test_mcp_disabled_with_no_servers_and_no_server_dir(tmp_path: Path) -> None:
    a = app(access={"llm": "high", "mcp": False}, mcp_servers=[])
    assert issues_for(repo(tmp_path, [a], [])) == []


# --- app field checks -------------------------------------------------------


@pytest.mark.parametrize(
    ("overrides", "fragment"),
    [
        ({"owner_group_id": "00000000-0000-0000-0000-0000000000A1"}, "owner_group_id: must be a lowercase GUID"),
        ({"client_id": "not-a-guid"}, "client_id: must be a lowercase GUID"),
        ({"token_type": "user"}, "token_type: must be one of delegated | app_only"),
        ({"access": {"llm": "max", "mcp": True}}, "access.llm: must be one of none | standard | high"),
        ({"access": {"llm": "none", "mcp": "yes"}}, "access.mcp: must be true or false"),
        ({"access": {"llm": "none"}}, "access.mcp: required"),
        ({"access": {"llm": "none", "mcp": True, "x": 1}}, "access.x: unknown key"),
        ({"access": "all"}, "access: must be a mapping"),
        ({"mcp_servers": "vendor"}, "mcp_servers: must be a list"),
        ({"mcp_servers": ["vendor", "vendor"]}, "mcp_servers: duplicate entry 'vendor'"),
        ({"mcp_servers": ["Bad Name"]}, "mcp_servers[0]: must be a server name"),
        ({"enabled": "true"}, "enabled: must be true or false"),
        ({"colour": "blue"}, "colour: unknown key"),
    ],
)
def test_app_field_errors(tmp_path: Path, overrides: dict[str, Any], fragment: str) -> None:
    found = issues_for(repo(tmp_path, [app(**overrides)], [server()]))
    assert any(fragment in f for f in found), found
    assert all(f.startswith("apps/dev/chat-app.yaml: ") for f in found)


def test_app_missing_field(tmp_path: Path) -> None:
    a = app()
    del a["enabled"]
    assert single(repo(tmp_path, [a], [server()])) == "apps/dev/chat-app.yaml: enabled: required"


def test_app_key_pattern(tmp_path: Path) -> None:
    write(tmp_path, "apps", "9bad", app("9bad"))
    found = issues_for(tmp_path)
    assert any("app_key: must be matching" in f for f in found)


def test_app_key_must_equal_file_stem(tmp_path: Path) -> None:
    write(tmp_path, "apps", "other-name", app("chat-app"))
    write(tmp_path, "servers", "vendor", server())
    assert "must equal the file name 'other-name'" in single(tmp_path)


def test_mcp_servers_must_be_empty_when_mcp_off(tmp_path: Path) -> None:
    a = app(access={"llm": "standard", "mcp": False})
    assert "must be empty when access.mcp is false" in single(repo(tmp_path, [a], [server()]))


def test_yaml_11_booleans_are_rejected(tmp_path: Path) -> None:
    text = yaml.safe_dump(app()).replace("enabled: true", "enabled: yes")
    write(tmp_path, "apps", "chat-app", text)
    write(tmp_path, "servers", "vendor", server())
    assert "enabled: must be true or false, found 'yes'" in single(tmp_path)


# --- server field checks ----------------------------------------------------


@pytest.mark.parametrize(
    ("overrides", "fragment"),
    [
        ({"url": "http://mcp.example.invalid"}, "url: must be an https URL"),
        ({"url": "https://"}, "url: must be an https URL"),
        ({"url": "https://u:p@mcp.example.invalid"}, "url: must not contain credentials"),
        ({"url": 5}, "url: must be an https URL"),
        ({"location": "cloud"}, "location: must be one of spoke | datacentre | external"),
        ({"data_class": "secret"}, "data_class: must be one of"),
        ({"tools": []}, "tools: must be a non-empty list"),
        ({"tools": ["search"]}, "tools[0]: must be a mapping"),
        ({"tools": [{"name": "s", "class": "admin"}]}, "tools[0].class: must be one of read | write"),
        ({"tools": [{"name": "", "class": "read"}]}, "tools[0].name: must be a non-empty string"),
        ({"tools": [{"name": "s"}]}, "tools[0].class: required"),
        ({"tools": [{"name": "s", "class": "read"}, {"name": "s", "class": "write"}]}, "tools[1].name: duplicate tool name"),
        ({"credential": "vault"}, "credential: must be a mapping"),
        ({"credential": {"type": "basic"}}, "credential.type: must be one of on_behalf_of | vendor_token"),
        ({"credential": {"type": "vendor_token", "secret_name": "bad_name!"}}, "credential.secret_name: must be a Key Vault secret name"),
        ({"credential": {"type": "vendor_token"}}, "credential.secret_name: required"),
        ({"credential": {"type": "vendor_token", "secret_name": "s", "scopes": []}}, "credential.scopes: unknown key"),
        ({"entitlement_role_display_name": " "}, "entitlement_role_display_name: must be a non-empty string"),
        ({"owner": "me"}, "owner: unknown key"),
    ],
)
def test_server_field_errors(tmp_path: Path, overrides: dict[str, Any], fragment: str) -> None:
    found = issues_for(repo(tmp_path, [], [server(**overrides)]))
    assert any(fragment in f for f in found), found
    assert all(f.startswith("servers/dev/vendor.yaml: ") for f in found)


def test_vendor_token_needs_entitlement_role(tmp_path: Path) -> None:
    s = server()
    del s["entitlement_role_display_name"]
    assert "required for vendor_token servers" in single(repo(tmp_path, [], [s]))


def test_on_behalf_of_forbids_entitlement_role(tmp_path: Path) -> None:
    s = obo_server()
    s["entitlement_role_display_name"] = "Docs User"
    assert "not allowed for on_behalf_of servers" in single(repo(tmp_path, [], [s]))


@pytest.mark.parametrize(
    ("cred", "fragment"),
    [
        ({"api_client_id": "X"}, "credential.api_client_id: must be a lowercase GUID"),
        ({"scopes": []}, "credential.scopes: must not be empty"),
        ({"scopes": ["has space"]}, "credential.scopes[0]: must be a scope name"),
    ],
)
def test_on_behalf_of_credential_errors(tmp_path: Path, cred: dict[str, Any], fragment: str) -> None:
    s = obo_server()
    s["credential"] = {**s["credential"], **cred}
    assert fragment in single(repo(tmp_path, [], [s]))


def test_server_name_must_equal_stem(tmp_path: Path) -> None:
    write(tmp_path, "servers", "vendor2", server("vendor"))
    assert "must equal the file name 'vendor2'" in single(tmp_path)


# --- cross checks -----------------------------------------------------------


def test_unknown_server_reference(tmp_path: Path) -> None:
    a = app(mcp_servers=["vendor", "missing"])
    assert single(repo(tmp_path, [a], [server()])) == (
        "apps/dev/chat-app.yaml: mcp_servers[1]: server 'missing' has no manifest in servers/dev/"
    )


def test_server_from_other_env_does_not_count(tmp_path: Path) -> None:
    write(tmp_path, "apps", "chat-app", app())
    write(tmp_path, "servers", "vendor", server(), env="uat")
    assert "has no manifest in servers/dev/" in single(tmp_path)


def test_app_only_cannot_use_on_behalf_of(tmp_path: Path) -> None:
    a = app(token_type="app_only", mcp_servers=["vendor", "docs"])
    assert "app_only apps cannot use on_behalf_of server 'docs'" in single(
        repo(tmp_path, [a], [server(), obo_server()])
    )


def test_delegated_can_use_on_behalf_of(tmp_path: Path) -> None:
    assert issues_for(repo(tmp_path, [app(mcp_servers=["docs"])], [obo_server()])) == []


def test_client_id_unique(tmp_path: Path) -> None:
    found = single(repo(tmp_path, [app("app-one"), app("app-two")], [server()]))
    assert found.startswith("apps/dev/app-two.yaml: client_id:")
    assert "already used by apps/dev/app-one.yaml" in found


def test_duplicate_keys_across_files() -> None:
    manifests = [vm.Manifest("a.yaml", "x", {"name": "x"}), vm.Manifest("b.yaml", "x", {"name": "x"})]
    assert [str(i) for i in vm.check_unique(manifests, "name", "server name")] == [
        "b.yaml: name: server name 'x' is already used by a.yaml"
    ]


# --- file loading -----------------------------------------------------------


@pytest.mark.parametrize(
    ("text", "fragment"),
    [
        ("", "<top level>: must be a mapping, found empty"),
        ("- a\n- b\n", "<top level>: must be a mapping, found list"),
        ("app_key: [unclosed\n", "<yaml>: not valid YAML"),
        ("app_key: a\napp_key: b\n", "duplicate key 'app_key'"),
    ],
)
def test_bad_files(tmp_path: Path, text: str, fragment: str) -> None:
    write(tmp_path, "apps", "chat-app", text)
    found = single(tmp_path)
    assert found.startswith("apps/dev/chat-app.yaml: ") and fragment in found


def test_yml_files_are_flagged(tmp_path: Path) -> None:
    write(tmp_path, "apps", "chat-app", app(), suffix=".yml")
    assert "only .yaml files are read" in single(tmp_path)


def test_unreadable_file(tmp_path: Path) -> None:
    (tmp_path / "apps" / "dev" / "chat-app.yaml").mkdir(parents=True)
    manifest, found = vm.load_manifest(tmp_path / "apps" / "dev" / "chat-app.yaml", tmp_path)
    assert manifest is None and "cannot read" in str(found[0])


def test_complex_mapping_key_is_rejected(tmp_path: Path) -> None:
    write(tmp_path, "apps", "chat-app", "? [a, b]\n: 1\n")
    assert "<yaml>: not valid YAML" in single(tmp_path)


# --- Entra check ------------------------------------------------------------


def completed(code: int, stderr: str = "") -> subprocess.CompletedProcess[str]:
    return subprocess.CompletedProcess([], code, stdout="", stderr=stderr)


def test_az_found() -> None:
    calls: list[list[str]] = []

    def runner(cmd: list[str], **kwargs: Any) -> subprocess.CompletedProcess[str]:
        calls.append(cmd)
        assert kwargs["timeout"] == vm.AZ_TIMEOUT_SECONDS and kwargs["check"] is False
        return completed(0)

    assert vm.az_sp_exists("abc", runner=runner) is True
    assert calls[0][:5] == ["az", "ad", "sp", "show", "--id"] and "abc" in calls[0]


def test_az_not_found() -> None:
    err = "ERROR: Resource 'abc' does not exist or one of its queried reference-property objects are not present."
    assert vm.az_sp_exists("abc", runner=lambda *a, **k: completed(3, err)) is False


@pytest.mark.parametrize(
    ("effect", "fragment"),
    [
        (FileNotFoundError(), "az CLI not found"),
        (subprocess.TimeoutExpired("az", 30), "timed out after 30s"),
        (completed(1, "Please run 'az login'"), "failed with exit 1: Please run 'az login'"),
        (completed(1, ""), "no error output"),
    ],
)
def test_az_errors(effect: Any, fragment: str) -> None:
    def runner(*args: Any, **kwargs: Any) -> subprocess.CompletedProcess[str]:
        if isinstance(effect, BaseException):
            raise effect
        return effect

    with pytest.raises(vm.EntraLookupError, match=fragment):
        vm.az_sp_exists("abc", runner=runner)


def test_entra_check_excludes_missing_clients(tmp_path: Path, capsys: pytest.CaptureFixture[str]) -> None:
    root = tmp_path / "repo"
    shutil.copytree(EXAMPLES, root)
    out = tmp_path / "excluded.json"
    gone = {"00000000-0000-0000-0000-0000000000c2"}
    code = vm.main(
        ["--env", "dev", "--root", str(root), "--entra-check", "--excluded-out", str(out)],
        sp_exists=lambda cid: cid not in gone,
    )
    assert code == 0
    assert json.loads(out.read_text()) == ["example-agent"]
    stdout = capsys.readouterr().out
    assert "EXCLUDED apps/dev/example-agent.yaml" in stdout and "VALID." in stdout


def test_entra_check_all_present_writes_empty_list(tmp_path: Path) -> None:
    out = tmp_path / "excluded.json"
    args = ["--env", "dev", "--root", str(EXAMPLES), "--entra-check", "--excluded-out", str(out)]
    assert vm.main(args, sp_exists=lambda cid: True) == 0
    assert json.loads(out.read_text()) == []


def test_entra_lookup_failure_exits_2(tmp_path: Path, capsys: pytest.CaptureFixture[str]) -> None:
    def broken(cid: str) -> bool:
        raise vm.EntraLookupError("not logged in")

    out = tmp_path / "excluded.json"
    args = ["--env", "dev", "--root", str(EXAMPLES), "--entra-check", "--excluded-out", str(out)]
    assert vm.main(args, sp_exists=broken) == 2
    assert "not logged in" in capsys.readouterr().err
    assert not out.exists()


def test_entra_not_run_when_invalid(tmp_path: Path) -> None:
    calls: list[str] = []
    repo(tmp_path, [app(token_type="bad")], [server()])

    def sp_exists(cid: str) -> bool:
        calls.append(cid)
        return True

    assert vm.main(["--env", "dev", "--root", str(tmp_path), "--entra-check"], sp_exists=sp_exists) == 1
    assert calls == []


# --- CLI usage --------------------------------------------------------------


def test_invalid_exit_1(tmp_path: Path, capsys: pytest.CaptureFixture[str]) -> None:
    repo(tmp_path, [app(client_id="x")], [server()])
    assert vm.main(["--env", "dev", "--root", str(tmp_path)]) == 1
    out = capsys.readouterr().out
    assert "ERROR apps/dev/chat-app.yaml: client_id:" in out and "INVALID: 1 error(s)." in out


@pytest.mark.parametrize(
    "args",
    [
        ["--env", "../dev", "--root", "{root}"],
        ["--env", "dev", "--root", "{root}/nope"],
        ["--env", "prod", "--root", "{root}"],
        ["--env", "dev", "--root", "{root}", "--excluded-out", "x.json"],
        ["--root", "{root}"],
    ],
)
def test_usage_errors(tmp_path: Path, args: list[str]) -> None:
    repo(tmp_path, [app()], [server()])
    with pytest.raises(SystemExit) as exc:
        vm.main([a.replace("{root}", str(tmp_path)) for a in args])
    assert exc.value.code == 2
