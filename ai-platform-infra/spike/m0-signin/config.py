"""Environment configuration for the M0 sign-in stub MCP server.

Throwaway spike code (plan gate G7). Never deploy to production.
"""

from __future__ import annotations

import re
from dataclasses import dataclass
from typing import Mapping
from urllib.parse import urlsplit

ENTRA_HOST = "https://login.microsoftonline.com"
DEFAULT_SCOPE_TEMPLATE = "{resource}/mcp.invoke"
DEFAULT_REQUIRED_ROLE = "Mcp.Invoke"
DEFAULT_ALLOWED_ORIGINS = ("https://claude.ai", "https://claude.com")
SERVER_PATH_PREFIX = "/ai/mcp"
PRM_WELL_KNOWN = "/.well-known/oauth-protected-resource"

_GUID = re.compile(r"^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$")
_SERVER_NAME = re.compile(r"^[a-z0-9][a-z0-9-]{0,62}$")


class ConfigError(ValueError):
    """Raised when the environment does not describe a usable configuration."""


@dataclass(frozen=True)
class Settings:
    tenant_id: str
    api_audiences: tuple[str, ...]
    public_base_url: str
    scope_template: str
    servers: tuple[str, ...]
    required_role: str
    authorization_server: str
    token_issuer: str
    jwks_url: str
    allowed_origins: tuple[str, ...]
    jwks_ttl_seconds: int

    @property
    def required_scope(self) -> str:
        """Short scope name that must appear in the `scp` claim (e.g. mcp.invoke)."""
        return self.scope_template.rstrip("/").rsplit("/", 1)[-1]

    def resource_url(self, server: str) -> str:
        return f"{self.public_base_url}{SERVER_PATH_PREFIX}/{server}"

    def metadata_url(self, server: str) -> str:
        return f"{self.public_base_url}{PRM_WELL_KNOWN}{SERVER_PATH_PREFIX}/{server}"

    def scope_for(self, server: str) -> str:
        return self.scope_template.format(resource=self.resource_url(server))


def _split_csv(value: str) -> tuple[str, ...]:
    return tuple(item.strip() for item in value.split(",") if item.strip())


def _require(env: Mapping[str, str], key: str) -> str:
    value = env.get(key, "").strip()
    if not value:
        raise ConfigError(f"{key} is required")
    return value


def _parse_tenant(env: Mapping[str, str]) -> str:
    tenant = _require(env, "TENANT_ID")
    if not _GUID.match(tenant):
        raise ConfigError("TENANT_ID must be the tenant GUID, not a domain name")
    return tenant.lower()


def _parse_base_url(env: Mapping[str, str]) -> str:
    base = _require(env, "PUBLIC_BASE_URL").rstrip("/")
    parts = urlsplit(base)
    is_local = parts.hostname in ("localhost", "127.0.0.1")
    if parts.scheme != "https" and not (is_local and parts.scheme == "http"):
        raise ConfigError("PUBLIC_BASE_URL must use https (http only for localhost)")
    if parts.path or parts.query or parts.fragment:
        raise ConfigError("PUBLIC_BASE_URL must be an origin with no path, query or fragment")
    return f"{parts.scheme.lower()}://{parts.netloc.lower()}"


def _parse_servers(env: Mapping[str, str]) -> tuple[str, ...]:
    servers = _split_csv(env.get("SERVERS", "stub"))
    bad = [name for name in servers if not _SERVER_NAME.match(name)]
    if not servers or bad:
        raise ConfigError(f"SERVERS must be lowercase names like 'stub,servicenow'; invalid: {bad}")
    return servers


def load_settings(env: Mapping[str, str]) -> Settings:
    """Build Settings from environment variables, failing fast on bad input."""
    tenant = _parse_tenant(env)
    audiences = _split_csv(_require(env, "API_AUDIENCES"))
    v2_issuer = f"{ENTRA_HOST}/{tenant}/v2.0"
    return Settings(
        tenant_id=tenant,
        api_audiences=audiences,
        public_base_url=_parse_base_url(env),
        scope_template=env.get("SCOPE", DEFAULT_SCOPE_TEMPLATE).strip(),
        servers=_parse_servers(env),
        required_role=env.get("REQUIRED_ROLE", DEFAULT_REQUIRED_ROLE).strip(),
        authorization_server=env.get("AUTHORIZATION_SERVER", v2_issuer).strip(),
        token_issuer=env.get("TOKEN_ISSUER", v2_issuer).strip(),
        jwks_url=env.get("JWKS_URL", f"{ENTRA_HOST}/{tenant}/discovery/v2.0/keys").strip(),
        allowed_origins=_split_csv(env.get("ALLOWED_ORIGINS", ",".join(DEFAULT_ALLOWED_ORIGINS))),
        jwks_ttl_seconds=int(env.get("JWKS_TTL_SECONDS", "3600")),
    )
