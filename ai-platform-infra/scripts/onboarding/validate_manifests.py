#!/usr/bin/env python3
"""Validate the onboarding manifests of one environment (plan section 6).

Reads <root>/apps/<env>/*.yaml and <root>/servers/<env>/*.yaml, checks each file
against the manifest schema, then checks the files against each other.

With --entra-check, each app's client ID is looked up with `az ad sp show`. Apps whose
client no longer exists are reported and written to --excluded-out, but are not
errors, so one deleted client cannot block other apps (plan section 5).

Exit codes: 0 valid, 1 invalid, 2 usage error or Entra lookup failure.
"""
from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
from collections.abc import Callable, Iterable, Mapping, Sequence
from dataclasses import dataclass
from pathlib import Path
from typing import Any
from urllib.parse import urlsplit

import yaml

EXIT_VALID = 0
EXIT_INVALID = 1
EXIT_USAGE = 2

GUID_RE = re.compile(r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")
APP_KEY_RE = re.compile(r"^[a-z][a-z0-9-]{1,40}$")
SERVER_NAME_RE = re.compile(r"^[a-z][a-z0-9-]{1,30}$")
SECRET_NAME_RE = re.compile(r"^[a-zA-Z0-9-]{1,127}$")
SCOPE_RE = re.compile(r"^\S+$")
ENV_RE = re.compile(r"^[a-z][a-z0-9-]{0,15}$")

APP_KEYS = frozenset(
    {"app_key", "owner_group_id", "client_id", "token_type", "access", "mcp_servers", "enabled"}
)
ACCESS_KEYS = frozenset({"llm", "mcp"})
TOKEN_TYPES = ("delegated", "app_only")
LLM_TIERS = ("none", "standard", "high")

SERVER_REQUIRED = frozenset({"name", "url", "location", "credential", "tools", "data_class"})
SERVER_KEYS = SERVER_REQUIRED | {"entitlement_role_display_name"}
LOCATIONS = ("spoke", "datacentre", "external")
DATA_CLASSES = ("public", "internal", "confidential", "restricted")
TOOL_KEYS = frozenset({"name", "class"})
TOOL_CLASSES = ("read", "write")
OBO = "on_behalf_of"
VENDOR = "vendor_token"
CREDENTIAL_KEYS = {
    OBO: frozenset({"type", "api_client_id", "scopes"}),
    VENDOR: frozenset({"type", "secret_name"}),
}

AZ_TIMEOUT_SECONDS = 30.0
NOT_FOUND_MARKERS = ("does not exist", "Request_ResourceNotFound", "was not found")


@dataclass(frozen=True)
class Issue:
    file: str
    field: str
    message: str

    def __str__(self) -> str:
        return f"{self.file}: {self.field}: {self.message}"


@dataclass(frozen=True)
class Manifest:
    label: str  # path relative to the manifest root, used in messages
    stem: str
    data: Mapping[str, Any]


class EntraLookupError(Exception):
    """Entra could not be asked, as opposed to Entra answering 'not found'."""


SpExists = Callable[[str], bool]


# ---------------------------------------------------------------------------
# YAML loading. Booleans follow YAML 1.2 (true/false only) to match Terraform's
# yamldecode, and duplicate keys are rejected instead of silently overwritten.
# ---------------------------------------------------------------------------


class ManifestLoader(yaml.SafeLoader):
    """SafeLoader with YAML 1.2 booleans and duplicate-key detection."""


ManifestLoader.yaml_implicit_resolvers = {
    first: [r for r in resolvers if r[0] != "tag:yaml.org,2002:bool"]
    for first, resolvers in yaml.SafeLoader.yaml_implicit_resolvers.items()
}
ManifestLoader.add_implicit_resolver(
    "tag:yaml.org,2002:bool",
    re.compile(r"^(?:true|True|TRUE|false|False|FALSE)$"),
    list("tTfF"),
)


def _construct_unique_mapping(loader: ManifestLoader, node: yaml.MappingNode) -> dict[Any, Any]:
    seen: set[Any] = set()
    for key_node, _ in node.value:
        key = loader.construct_object(key_node, deep=True)
        if not isinstance(key, (str, int, float, bool)):
            continue  # unhashable keys are rejected by construct_mapping below
        if key in seen:
            raise yaml.constructor.ConstructorError(
                None, None, f"duplicate key {key!r}", key_node.start_mark
            )
        seen.add(key)
    return loader.construct_mapping(node, deep=True)


ManifestLoader.add_constructor(
    yaml.resolver.BaseResolver.DEFAULT_MAPPING_TAG, _construct_unique_mapping
)


def load_manifest(path: Path, root: Path) -> tuple[Manifest | None, list[Issue]]:
    label = path.relative_to(root).as_posix()
    try:
        data = yaml.load(path.read_text(encoding="utf-8"), Loader=ManifestLoader)
    except OSError as exc:
        return None, [Issue(label, "<file>", f"cannot read: {exc.strerror}")]
    except yaml.YAMLError as exc:
        return None, [Issue(label, "<yaml>", f"not valid YAML: {exc}".replace("\n", " "))]
    if not isinstance(data, dict):
        kind = "empty" if data is None else type(data).__name__
        return None, [Issue(label, "<top level>", f"must be a mapping, found {kind}")]
    return Manifest(label, path.stem, data), []


def load_dir(directory: Path, root: Path) -> tuple[list[Manifest], list[Issue]]:
    """Load every *.yaml file. A missing directory means no manifests of that kind."""
    if not directory.is_dir():
        return [], []
    manifests: list[Manifest] = []
    issues = [
        Issue(p.relative_to(root).as_posix(), "<file>", "only .yaml files are read; rename to .yaml")
        for p in sorted(directory.glob("*.yml"))
    ]
    for path in sorted(directory.glob("*.yaml")):
        manifest, file_issues = load_manifest(path, root)
        issues.extend(file_issues)
        if manifest:
            manifests.append(manifest)
    return manifests, issues


# ---------------------------------------------------------------------------
# Field checks. Each returns a list of issues; empty means the value is fine.
# ---------------------------------------------------------------------------


def check_keys(
    data: Mapping[str, Any], allowed: Iterable[str], required: Iterable[str], file: str, prefix: str = ""
) -> list[Issue]:
    allowed_set = set(allowed)
    unknown = [Issue(file, f"{prefix}{k}", "unknown key") for k in data if k not in allowed_set]
    missing = [Issue(file, f"{prefix}{k}", "required") for k in sorted(required) if k not in data]
    return unknown + missing


def check_pattern(value: Any, pattern: re.Pattern[str], file: str, field: str, what: str) -> list[Issue]:
    if isinstance(value, str) and pattern.fullmatch(value):
        return []
    return [Issue(file, field, f"must be {what}, found {value!r}")]


def check_guid(value: Any, file: str, field: str) -> list[Issue]:
    return check_pattern(value, GUID_RE, file, field, "a lowercase GUID")


def check_enum(value: Any, choices: Sequence[str], file: str, field: str) -> list[Issue]:
    if isinstance(value, str) and value in choices:
        return []
    return [Issue(file, field, f"must be one of {' | '.join(choices)}, found {value!r}")]


def check_bool(value: Any, file: str, field: str) -> list[Issue]:
    if isinstance(value, bool):
        return []
    return [Issue(file, field, f"must be true or false, found {value!r}")]


def check_https_url(value: Any, file: str, field: str) -> list[Issue]:
    parts = urlsplit(value) if isinstance(value, str) else None
    if parts is None or parts.scheme != "https" or not parts.hostname:
        return [Issue(file, field, f"must be an https URL with a host, found {value!r}")]
    if parts.username or parts.password:
        return [Issue(file, field, "must not contain credentials")]
    return []


def check_name_list(
    value: Any, pattern: re.Pattern[str], file: str, field: str, what: str, non_empty: bool
) -> list[Issue]:
    if not isinstance(value, list):
        return [Issue(file, field, f"must be a list, found {type(value).__name__}")]
    if non_empty and not value:
        return [Issue(file, field, "must not be empty")]
    issues: list[Issue] = []
    for index, item in enumerate(value):
        issues += check_pattern(item, pattern, file, f"{field}[{index}]", what)
    duplicates = sorted({v for v in value if isinstance(v, str) and value.count(v) > 1})
    issues += [Issue(file, field, f"duplicate entry {d!r}") for d in duplicates]
    return issues


def check_stem(value: Any, manifest: Manifest, field: str) -> list[Issue]:
    if isinstance(value, str) and value != manifest.stem:
        return [Issue(manifest.label, field, f"{value!r} must equal the file name {manifest.stem!r}")]
    return []


# ---------------------------------------------------------------------------
# App manifests
# ---------------------------------------------------------------------------


def validate_access(access: Any, file: str) -> list[Issue]:
    if not isinstance(access, dict):
        return [Issue(file, "access", "must be a mapping with llm and mcp")]
    issues = check_keys(access, ACCESS_KEYS, ACCESS_KEYS, file, "access.")
    if "llm" in access:
        issues += check_enum(access["llm"], LLM_TIERS, file, "access.llm")
    if "mcp" in access:
        issues += check_bool(access["mcp"], file, "access.mcp")
    return issues


def validate_app(m: Manifest) -> list[Issue]:
    d, f = m.data, m.label
    issues = check_keys(d, APP_KEYS, APP_KEYS, f)
    if "app_key" in d:
        issues += check_pattern(d["app_key"], APP_KEY_RE, f, "app_key", f"matching {APP_KEY_RE.pattern}")
        issues += check_stem(d["app_key"], m, "app_key")
    for field in ("owner_group_id", "client_id"):
        if field in d:
            issues += check_guid(d[field], f, field)
    if "token_type" in d:
        issues += check_enum(d["token_type"], TOKEN_TYPES, f, "token_type")
    if "access" in d:
        issues += validate_access(d["access"], f)
    if "mcp_servers" in d:
        issues += check_name_list(
            d["mcp_servers"], SERVER_NAME_RE, f, "mcp_servers", "a server name", non_empty=False
        )
        mcp_off = isinstance(d.get("access"), dict) and d["access"].get("mcp") is False
        if mcp_off and d["mcp_servers"]:
            issues.append(Issue(f, "mcp_servers", "must be empty when access.mcp is false"))
    if "enabled" in d:
        issues += check_bool(d["enabled"], f, "enabled")
    return issues


# ---------------------------------------------------------------------------
# Server manifests
# ---------------------------------------------------------------------------


def validate_credential(cred: Any, file: str) -> list[Issue]:
    if not isinstance(cred, dict):
        return [Issue(file, "credential", "must be a mapping with a type")]
    ctype = cred.get("type")
    if ctype not in CREDENTIAL_KEYS:
        return check_enum(ctype, tuple(CREDENTIAL_KEYS), file, "credential.type")
    keys = CREDENTIAL_KEYS[ctype]
    issues = check_keys(cred, keys, keys, file, "credential.")
    if ctype == OBO:
        if "api_client_id" in cred:
            issues += check_guid(cred["api_client_id"], file, "credential.api_client_id")
        if "scopes" in cred:
            issues += check_name_list(
                cred["scopes"], SCOPE_RE, file, "credential.scopes", "a scope name", non_empty=True
            )
    elif "secret_name" in cred:
        issues += check_pattern(
            cred["secret_name"], SECRET_NAME_RE, file, "credential.secret_name",
            f"a Key Vault secret name matching {SECRET_NAME_RE.pattern}",
        )
    return issues


def validate_entitlement(d: Mapping[str, Any], file: str) -> list[Issue]:
    cred = d.get("credential")
    ctype = cred.get("type") if isinstance(cred, dict) else None
    field = "entitlement_role_display_name"
    present = field in d
    if ctype == OBO and present:
        return [Issue(file, field, "not allowed for on_behalf_of servers")]
    if ctype == VENDOR and not present:
        return [Issue(file, field, "required for vendor_token servers")]
    if present and not (isinstance(d[field], str) and d[field].strip()):
        return [Issue(file, field, "must be a non-empty string")]
    return []


def validate_tools(tools: Any, file: str) -> list[Issue]:
    if not isinstance(tools, list) or not tools:
        return [Issue(file, "tools", "must be a non-empty list of {name, class}")]
    issues: list[Issue] = []
    names: list[str] = []
    for index, tool in enumerate(tools):
        field = f"tools[{index}]"
        if not isinstance(tool, dict):
            issues.append(Issue(file, field, "must be a mapping with name and class"))
            continue
        issues += check_keys(tool, TOOL_KEYS, TOOL_KEYS, file, f"{field}.")
        name = tool.get("name")
        if "name" in tool and not (isinstance(name, str) and name.strip()):
            issues.append(Issue(file, f"{field}.name", "must be a non-empty string"))
        if "class" in tool:
            issues += check_enum(tool["class"], TOOL_CLASSES, file, f"{field}.class")
        if isinstance(name, str):
            if name in names:
                issues.append(Issue(file, f"{field}.name", f"duplicate tool name {name!r}"))
            names.append(name)
    return issues


def validate_server(m: Manifest) -> list[Issue]:
    d, f = m.data, m.label
    issues = check_keys(d, SERVER_KEYS, SERVER_REQUIRED, f)
    if "name" in d:
        issues += check_pattern(d["name"], SERVER_NAME_RE, f, "name", f"matching {SERVER_NAME_RE.pattern}")
        issues += check_stem(d["name"], m, "name")
    if "url" in d:
        issues += check_https_url(d["url"], f, "url")
    if "location" in d:
        issues += check_enum(d["location"], LOCATIONS, f, "location")
    if "credential" in d:
        issues += validate_credential(d["credential"], f)
    issues += validate_entitlement(d, f)
    if "tools" in d:
        issues += validate_tools(d["tools"], f)
    if "data_class" in d:
        issues += check_enum(d["data_class"], DATA_CLASSES, f, "data_class")
    return issues


# ---------------------------------------------------------------------------
# Cross-file checks
# ---------------------------------------------------------------------------


def check_unique(manifests: Sequence[Manifest], field: str, what: str) -> list[Issue]:
    first_seen: dict[str, str] = {}
    issues: list[Issue] = []
    for m in manifests:
        value = m.data.get(field)
        if not isinstance(value, str):
            continue
        if value in first_seen:
            issues.append(Issue(m.label, field, f"{what} {value!r} is already used by {first_seen[value]}"))
        else:
            first_seen[value] = m.label
    return issues


def server_credential_types(servers: Sequence[Manifest]) -> dict[str, str | None]:
    result: dict[str, str | None] = {}
    for s in servers:
        name = s.data.get("name")
        cred = s.data.get("credential")
        if isinstance(name, str):
            result[name] = cred.get("type") if isinstance(cred, dict) else None
    return result


def check_app_servers(app: Manifest, server_types: Mapping[str, str | None], env: str) -> list[Issue]:
    refs = app.data.get("mcp_servers")
    if not isinstance(refs, list):
        return []
    issues: list[Issue] = []
    for index, ref in enumerate(refs):
        field = f"mcp_servers[{index}]"
        if not isinstance(ref, str):
            continue
        if ref not in server_types:
            issues.append(Issue(app.label, field, f"server {ref!r} has no manifest in servers/{env}/"))
        elif app.data.get("token_type") == "app_only" and server_types[ref] == OBO:
            issues.append(
                Issue(app.label, field, f"app_only apps cannot use on_behalf_of server {ref!r}: there is no user to act for")
            )
    return issues


def cross_check(apps: Sequence[Manifest], servers: Sequence[Manifest], env: str) -> list[Issue]:
    issues = check_unique(apps, "app_key", "app_key")
    issues += check_unique(apps, "client_id", "client_id")
    issues += check_unique(servers, "name", "server name")
    server_types = server_credential_types(servers)
    for app in apps:
        issues += check_app_servers(app, server_types, env)
    return issues


def validate_env(root: Path, env: str) -> tuple[list[Manifest], list[Manifest], list[Issue]]:
    apps, issues = load_dir(root / "apps" / env, root)
    servers, server_issues = load_dir(root / "servers" / env, root)
    issues += server_issues
    for app in apps:
        issues += validate_app(app)
    for server in servers:
        issues += validate_server(server)
    issues += cross_check(apps, servers, env)
    return apps, servers, issues


# ---------------------------------------------------------------------------
# Entra check
# ---------------------------------------------------------------------------


def az_sp_exists(
    client_id: str,
    runner: Callable[..., subprocess.CompletedProcess[str]] = subprocess.run,
    timeout: float = AZ_TIMEOUT_SECONDS,
) -> bool:
    """True if Entra has a service principal for the client ID. Read-only."""
    command = ["az", "ad", "sp", "show", "--id", client_id, "--query", "appId", "--output", "tsv"]
    try:
        result = runner(command, capture_output=True, text=True, timeout=timeout, check=False)
    except FileNotFoundError as exc:
        raise EntraLookupError("az CLI not found on PATH") from exc
    except subprocess.TimeoutExpired as exc:
        raise EntraLookupError(f"az ad sp show timed out after {timeout:g}s for {client_id}") from exc
    if result.returncode == 0:
        return True
    if any(marker in result.stderr for marker in NOT_FOUND_MARKERS):
        return False
    detail = result.stderr.strip()[:300] or "no error output"
    raise EntraLookupError(f"az ad sp show --id {client_id} failed with exit {result.returncode}: {detail}")


def find_missing_clients(apps: Sequence[Manifest], sp_exists: SpExists) -> list[Manifest]:
    """Apps whose client ID has no service principal. Raises EntraLookupError."""
    return [app for app in apps if not sp_exists(str(app.data["client_id"]))]


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------


def parse_args(argv: Sequence[str] | None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0])
    parser.add_argument("--env", required=True, help="environment folder name, for example dev")
    parser.add_argument("--root", required=True, type=Path, help="manifest repository root")
    parser.add_argument("--entra-check", action="store_true", help="look up each client ID with az")
    parser.add_argument("--excluded-out", type=Path, help="JSON list of excluded app_keys (needs --entra-check)")
    args = parser.parse_args(argv)
    if not ENV_RE.fullmatch(args.env):
        parser.error(f"--env must match {ENV_RE.pattern}, got {args.env!r}")
    if not args.root.is_dir():
        parser.error(f"--root {args.root} is not a directory")
    if args.excluded_out and not args.entra_check:
        parser.error("--excluded-out needs --entra-check")
    no_apps = not (args.root / "apps" / args.env).is_dir()
    if no_apps and not (args.root / "servers" / args.env).is_dir():
        parser.error(f"neither apps/{args.env}/ nor servers/{args.env}/ exists under {args.root}")
    return args


def report_entra(apps: Sequence[Manifest], sp_exists: SpExists, excluded_out: Path | None) -> None:
    missing = find_missing_clients(apps, sp_exists)
    for app in missing:
        print(
            f"EXCLUDED {app.label}: client_id {app.data['client_id']} not found in Entra; "
            f"tell owner group {app.data.get('owner_group_id')} and fix or delete the manifest"
        )
    if excluded_out:
        keys = [str(app.data["app_key"]) for app in missing]
        excluded_out.write_text(json.dumps(keys, indent=2) + "\n", encoding="utf-8")


def run(args: argparse.Namespace, sp_exists: SpExists) -> int:
    apps, servers, issues = validate_env(args.root, args.env)
    print(f"Checked {len(apps)} app and {len(servers)} server manifest(s) for env {args.env}.")
    for issue in issues:
        print(f"ERROR {issue}")
    if issues:
        print(f"INVALID: {len(issues)} error(s).")
        return EXIT_INVALID
    if args.entra_check:
        try:
            report_entra(apps, sp_exists, args.excluded_out)
        except (EntraLookupError, OSError) as exc:
            print(f"validate_manifests: Entra check failed, nothing excluded: {exc}", file=sys.stderr)
            return EXIT_USAGE
    print("VALID.")
    return EXIT_VALID


def main(argv: Sequence[str] | None = None, sp_exists: SpExists = az_sp_exists) -> int:
    return run(parse_args(argv), sp_exists)


if __name__ == "__main__":
    sys.exit(main())
