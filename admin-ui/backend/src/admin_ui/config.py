"""The two config files the reconciler applies: platform.yaml (base, hand-edited) and
access.yaml (what the admin UI edits). Shapes are strict; cross-references are
checked by check_references once the Terraform catalog (model deployments) is known.
"""

import os
import re
import tempfile
from pathlib import Path
from typing import Annotated, Any, Self
from urllib.parse import urlsplit

import yaml
from pydantic import AfterValidator, BaseModel, ConfigDict, Field, StringConstraints, model_validator

NAME_PATTERN = r"^[A-Za-z0-9._-]{1,64}$"
GROUP_KEY_PATTERN = r"^[A-Z][A-Z0-9-]{1,30}$"
APP_KEY_PATTERN = r"^[a-z][a-z0-9-]{1,63}$"
APP_NAME_PATTERN = r"^[a-z][a-z0-9-]{2,60}$"
GUID_PATTERN = r"^[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}$"
EMAIL_PATTERN = r"^[A-Za-z0-9._%+#-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$"
GATEWAY_BACKEND = "mcp-gateway"

Name = Annotated[str, StringConstraints(pattern=NAME_PATTERN)]
GroupKey = Annotated[str, StringConstraints(pattern=GROUP_KEY_PATTERN)]
AppKey = Annotated[str, StringConstraints(pattern=APP_KEY_PATTERN)]
Guid = Annotated[str, StringConstraints(pattern=GUID_PATTERN)]
Email = Annotated[str, StringConstraints(pattern=EMAIL_PATTERN, max_length=254)]


class ConfigError(ValueError):
    """The config is well-formed but inconsistent (references, allowlist, catalog)."""


def _origin(value: str) -> str:
    """scheme://host[:port] only: no path, query, user info or fragment."""
    parts = urlsplit(value)
    if parts.scheme not in ("http", "https") or not parts.hostname or parts.username or parts.password:
        raise ValueError(f"{value!r} is not an http(s) origin")
    if parts.path not in ("", "/") or parts.query or parts.fragment:
        raise ValueError(f"{value!r} must not have a path, query or fragment")
    return f"{parts.scheme}://{parts.netloc}"


def _member(value: str) -> str:
    if re.fullmatch(GUID_PATTERN, value) or re.fullmatch(EMAIL_PATTERN, value):
        return value
    raise ValueError(f"{value!r} is neither a user principal name nor an object ID")


def _redirect(value: str) -> str:
    if value.startswith("https://") or re.match(r"^http://localhost[:/]", value):
        return value
    raise ValueError(f"{value!r}: redirect URIs are https:// or http://localhost")


Origin = Annotated[str, AfterValidator(_origin)]
origin_only = _origin  # scheme://host[:port], for other modules' validators
Member = Annotated[str, AfterValidator(_member)]
RedirectUri = Annotated[str, AfterValidator(_redirect)]


class Strict(BaseModel):
    model_config = ConfigDict(extra="forbid", frozen=True)


# --- platform.yaml -------------------------------------------------------------


class PlatformApi(Strict):
    preauthorize_azure_cli: bool = False
    group_membership_claims: str = Field(
        default="ApplicationGroup", pattern=r"^(None|SecurityGroup|ApplicationGroup|All)$"
    )
    # Operators (owners) get the platform API's default role, to test with their own token.
    operator_role: bool = True


class KillSwitchSeed(Strict):
    global_: str = Field(default="false", alias="global", pattern=r"^(true|false)$")
    blocklist: str = Field(default="none", max_length=4096)


class ApimConfig(Strict):
    llm_tokens_per_minute: int = Field(gt=0, le=10_000_000)
    mcp_calls_per_minute: int = Field(gt=0, le=100_000)
    token_trace: bool = False
    log_user_upn: bool = False
    log_client_ip: bool = False
    kill_switch_seed: KillSwitchSeed = KillSwitchSeed()


class Approvals(Strict):
    # Two-step changes: Apply needs an approval by an operator other than the one who asked.
    require_distinct_approver: bool = False


class PlatformConfig(Strict):
    owners: list[Guid] = Field(min_length=1)
    platform_api: PlatformApi = PlatformApi()
    apim: ApimConfig
    approved_mcp_backends: list[Origin] = []
    approvals: Approvals = Approvals()


# --- access.yaml ---------------------------------------------------------------


class Group(Strict):
    description: str = Field(min_length=1, max_length=900)
    members: list[Member] = []


class McpServer(Strict):
    # "mcp-gateway", or an exact entry of platform.yaml approved_mcp_backends.
    backend: str = Field(min_length=1, max_length=200)
    groups: list[GroupKey] = []


class Model(Strict):
    groups: list[GroupKey] = []


class App(Strict):
    name: Annotated[str, StringConstraints(pattern=APP_NAME_PATTERN)]
    owner: Email
    description: str = Field(default="", max_length=500)
    create_registration: bool = False
    client_id: Guid | None = None
    llm_models: list[Name] = []
    mcp_servers: list[Name] = []
    sso_redirect_uris: list[RedirectUri] = []
    sso_groups: list[GroupKey] = []

    @model_validator(mode="after")
    def _one_registration(self) -> Self:
        if self.create_registration == (self.client_id is not None):
            raise ValueError("an app needs exactly one of create_registration: true or client_id")
        if self.sso_groups and not self.sso_redirect_uris:
            raise ValueError("sso_groups need sso_redirect_uris (an SSO frontend)")
        return self

    @property
    def is_sso(self) -> bool:
        return bool(self.sso_redirect_uris)


class AccessConfig(Strict):
    groups: dict[GroupKey, Group] = {}
    mcp_servers: dict[Name, McpServer] = {}
    models: dict[Name, Model] = {}
    apps: dict[AppKey, App] = {}
    retired_roles: list[Annotated[str, StringConstraints(pattern=r"^(LLM|MCP)\.Invoke\.[A-Za-z0-9._-]{1,64}$")]] = []


def check_references(access: AccessConfig, platform: PlatformConfig, deployments: frozenset[str]) -> None:
    """Every name used must exist; backends must be allowed; models must be procured."""
    errors: list[str] = []
    approved = set(platform.approved_mcp_backends)
    for name, server in access.mcp_servers.items():
        if server.backend != GATEWAY_BACKEND:
            try:
                origin = _origin(server.backend)
            except ValueError:
                origin = ""
            if origin != server.backend or origin not in approved:
                errors.append(
                    f"MCP server {name}: backend {server.backend!r} is not mcp-gateway or in approved_mcp_backends"
                )
    for name in access.models:
        if name not in deployments:
            errors.append(f"model {name} is not an Azure OpenAI deployment of this environment")
    users: list[tuple[str, list[str]]] = [
        *((f"MCP server {n}", s.groups) for n, s in access.mcp_servers.items()),
        *((f"model {n}", m.groups) for n, m in access.models.items()),
        *((f"app {k}", a.sso_groups) for k, a in access.apps.items()),
    ]
    errors += [f"{who}: unknown group {g}" for who, groups in users for g in groups if g not in access.groups]
    for key, app in access.apps.items():
        errors += [f"app {key}: unknown model {m}" for m in app.llm_models if m not in access.models]
        errors += [f"app {key}: unknown MCP server {s}" for s in app.mcp_servers if s not in access.mcp_servers]
    names = [a.name for a in access.apps.values()]
    errors += [f"app name {n} is used twice" for n in sorted({n for n in names if names.count(n) > 1})]
    if errors:
        raise ConfigError("; ".join(errors))


# --- files ---------------------------------------------------------------------


def _read(path: Path) -> dict[str, Any]:
    data = yaml.safe_load(path.read_text()) or {}
    if not isinstance(data, dict):
        raise ConfigError(f"{path} does not hold a mapping")
    return data


def load_platform(path: Path) -> PlatformConfig:
    return PlatformConfig.model_validate(_read(path))


def load_access(path: Path) -> AccessConfig:
    return AccessConfig.model_validate(_read(path))


def save_access(path: Path, config: AccessConfig) -> None:
    """Atomic, private (owner e-mails and object IDs). Comments in the file are not kept."""
    header = "# Desired access state, written by the admin UI. Plan and Apply to make Entra and APIM match.\n"
    body = yaml.safe_dump(config.model_dump(mode="json", exclude_defaults=True), sort_keys=False, allow_unicode=True)
    fd, tmp = tempfile.mkstemp(dir=path.parent, prefix=".access-", suffix=".yaml")
    try:
        with os.fdopen(fd, "w") as handle:
            handle.write(header + body)
        os.chmod(tmp, 0o600)
        os.replace(tmp, path)
    except BaseException:
        Path(tmp).unlink(missing_ok=True)
        raise
