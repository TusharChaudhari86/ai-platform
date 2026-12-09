"""The Entra and APIM objects the config asks for, as Graph and ARM bodies.

Pure functions: they mirror the former Terraform modules (entra_platform_api,
entra_mcp_gateway_api, res_groups, app_onboarding, apim_*), including the IDs
derived from names, so scopes and roles keep their IDs across rebuilds.
"""

import uuid
from dataclasses import dataclass

from admin_ui.config import GATEWAY_BACKEND, AccessConfig, App, PlatformConfig
from admin_ui.inputs import TfInputs
from admin_ui.ports import Obj
from admin_ui.render import KILL_SWITCH, LLM_BACKEND, LLM_PATH, LOGGERS, MCP_PATH_PREFIX

DEFAULT_ROLE = "00000000-0000-0000-0000-000000000000"
AZURE_CLI = "04b07795-8ddb-461a-bbee-02f9e1bf7b46"
MANAGED_TAG = "aiplat-admin-ui"
FORWARD_SCOPE = "mcp.forward"
FORWARD_ROLE = "MCP.Forward.All"
SCOPES = {
    "llm.invoke": ("Call LLMs", "Call language models through the AI platform."),
    "mcp.invoke": ("Call MCP tools", "Call MCP tools through the AI platform."),
}
LLM_OPERATIONS = {
    "chat-completions-v1": ("/v1/chat/completions", "Chat completions (v1)"),
    "embeddings-v1": ("/v1/embeddings", "Embeddings (v1)"),
    "chat-completions-deployment": (
        "/deployments/{deployment-id}/chat/completions",
        "Chat completions (by deployment)",
    ),
    "embeddings-deployment": ("/deployments/{deployment-id}/embeddings", "Embeddings (by deployment)"),
}

# Keys the engine uses for Entra objects.
PLATFORM, GATEWAY, VDI = "platform_api", "gateway_api", "vdi_client"


def object_id(identifier_uri: str, kind: str, value: str) -> str:
    """Terraform's uuidv5("url", "<uri>/<kind>/<value>")."""
    return str(uuid.uuid5(uuid.NAMESPACE_URL, f"{identifier_uri}/{kind}/{value}"))


def app_key(key: str) -> str:
    return f"app:{key}"


def group_key(key: str) -> str:
    return f"group:{key}"


# --- application roles and scopes ----------------------------------------------


def _role(uri: str, value: str, name: str, description: str, enabled: bool = True) -> Obj:
    return {
        "id": object_id(uri, "role", value),
        "value": value,
        "displayName": name,
        "description": description,
        "allowedMemberTypes": ["Application"],
        "isEnabled": enabled,
    }


def platform_roles(tf: TfInputs, access: AccessConfig, live_roles: list[Obj]) -> list[Obj]:
    """Active roles, retired roles (disabled) and roles no longer wanted (disabled first, removed later)."""
    uri = tf.entra_names.platform_api_uri
    active = [
        *(
            _role(uri, f"LLM.Invoke.{m}", f"Call model {m}", f"Applications that may call model deployment {m}.")
            for m in sorted(access.models)
        ),
        *(
            _role(uri, f"MCP.Invoke.{s}", f"Call MCP server {s}", f"Applications that may call MCP server {s}.")
            for s in sorted(access.mcp_servers)
        ),
    ]
    retired = [
        _role(uri, r, f"{r} (retired)", "Retired: kept disabled so its ID is never reused.", enabled=False)
        for r in sorted(access.retired_roles)
    ]
    wanted = {r["value"] for r in [*active, *retired]}
    leaving = [{**r, "isEnabled": False} for r in live_roles if r["value"] not in wanted]
    return [*active, *retired, *leaving]


def platform_scopes(tf: TfInputs) -> list[Obj]:
    uri = tf.entra_names.platform_api_uri
    return [
        {
            "id": object_id(uri, "scope", value),
            "value": value,
            "type": "User",
            "adminConsentDisplayName": name,
            "adminConsentDescription": description,
            "userConsentDisplayName": name,
            "userConsentDescription": description,
            "isEnabled": True,
        }
        for value, (name, description) in SCOPES.items()
    ]


# --- applications ----------------------------------------------------------------


def platform_api_body(tf: TfInputs, platform: PlatformConfig, access: AccessConfig, live_roles: list[Obj]) -> Obj:
    return {
        "displayName": tf.entra_names.platform_api,
        "identifierUris": [tf.entra_names.platform_api_uri],
        "signInAudience": "AzureADMyOrg",
        "groupMembershipClaims": platform.platform_api.group_membership_claims,
        "tags": [MANAGED_TAG],
        "api": {"requestedAccessTokenVersion": 2, "oauth2PermissionScopes": platform_scopes(tf)},
        "appRoles": platform_roles(tf, access, live_roles),
    }


def gateway_api_body(tf: TfInputs, platform: PlatformConfig) -> Obj:
    uri = tf.entra_names.mcp_gateway_api_uri
    scope = {
        "id": object_id(uri, "scope", FORWARD_SCOPE),
        "value": FORWARD_SCOPE,
        "type": "Admin",
        "adminConsentDisplayName": "Forward MCP calls",
        "adminConsentDescription": "Forward a signed-in user's MCP calls to mcp-gateway.",
        "isEnabled": True,
    }
    role = _role(uri, FORWARD_ROLE, "Forward MCP calls", "Forward MCP calls of applications to mcp-gateway.")
    return {
        "displayName": tf.entra_names.mcp_gateway_api,
        "identifierUris": [uri],
        "signInAudience": "AzureADMyOrg",
        "groupMembershipClaims": platform.platform_api.group_membership_claims,
        "tags": [MANAGED_TAG],
        "api": {"requestedAccessTokenVersion": 2, "oauth2PermissionScopes": [scope]},
        "appRoles": [role],
    }


def _scope_access(tf: TfInputs, platform_app_id: str, scopes: list[str]) -> list[Obj]:
    uri = tf.entra_names.platform_api_uri
    access = [{"id": object_id(uri, "scope", s), "type": "Scope"} for s in sorted(scopes)]
    return [{"resourceAppId": platform_app_id, "resourceAccess": access}] if access else []


def vdi_client_body(tf: TfInputs, platform_app_id: str) -> Obj:
    return {
        "displayName": tf.entra_names.vdi_client,
        "signInAudience": "AzureADMyOrg",
        "isFallbackPublicClient": True,
        "publicClient": {"redirectUris": ["http://localhost"]},
        "requiredResourceAccess": _scope_access(tf, platform_app_id, list(SCOPES)),
        "tags": [MANAGED_TAG],
    }


def app_scopes(app: App) -> list[str]:
    return [*(["llm.invoke"] if app.llm_models else []), *(["mcp.invoke"] if app.mcp_servers else [])]


def caller_app_body(tf: TfInputs, key: str, app: App, platform_app_id: str) -> Obj:
    body: Obj = {
        "displayName": app.name,
        "signInAudience": "AzureADMyOrg",
        "notes": f"Onboarded through the admin UI ({key}). Owner: {app.owner}. {app.description}".strip(),
        "tags": [MANAGED_TAG],
    }
    if app.is_sso:
        body = {
            **body,
            "web": {"redirectUris": sorted(app.sso_redirect_uris)},
            "requiredResourceAccess": _scope_access(tf, platform_app_id, app_scopes(app)),
        }
    return body


def platform_preauth(tf: TfInputs, platform: PlatformConfig) -> list[Obj]:
    if not platform.platform_api.preauthorize_azure_cli:
        return []
    ids = sorted(object_id(tf.entra_names.platform_api_uri, "scope", s) for s in SCOPES)
    return [{"appId": AZURE_CLI, "delegatedPermissionIds": ids}]


def gateway_preauth(tf: TfInputs, platform_app_id: str) -> list[Obj]:
    scope = object_id(tf.entra_names.mcp_gateway_api_uri, "scope", FORWARD_SCOPE)
    return [{"appId": platform_app_id, "delegatedPermissionIds": [scope]}]


def token_exchange_credential(tf: TfInputs) -> Obj:
    return {
        "name": tf.entra_names.token_exchange_credential,
        "description": f"APIM {tf.apim.name} exchanges callers' tokens for mcp-gateway tokens.",
        "audiences": ["api://AzureADTokenExchange"],
        "issuer": f"https://login.microsoftonline.com/{tf.tenant_id}/v2.0",
        "subject": tf.apim.token_exchange_identity.principal_id,
    }


# --- groups ----------------------------------------------------------------------


def granted(access: AccessConfig, key: str) -> tuple[list[str], list[str], list[str]]:
    """(models, MCP servers, SSO apps) a group grants."""
    models = sorted(m for m, cfg in access.models.items() if key in cfg.groups)
    servers = sorted(s for s, cfg in access.mcp_servers.items() if key in cfg.groups)
    sso = sorted(a for a, cfg in access.apps.items() if key in cfg.sso_groups)
    return models, servers, sso


def group_body(tf: TfInputs, access: AccessConfig, key: str) -> Obj:
    models, servers, sso = granted(access, key)
    text = " ".join(
        part
        for part in [
            access.groups[key].description,
            f"Grants LLM models: {', '.join(models)}." if models else "",
            f"Grants MCP servers: {', '.join(servers)}." if servers else "",
            f"Grants SSO apps: {', '.join(sso)}." if sso else "",
        ]
        if part
    )
    name = tf.group_name(key)
    return {
        "displayName": name,
        "description": text[:1024],
        "securityEnabled": True,
        "mailEnabled": False,
        "mailNickname": name.lower(),
    }


# --- assignments and grants --------------------------------------------------------


@dataclass(frozen=True, order=True)
class Assignment:
    resource: str  # key of the resource application (PLATFORM, GATEWAY, app:<key>)
    principal: str  # group:<key>, user:<oid> or the key of a client application
    role: str  # role value, or "" for the default role


@dataclass(frozen=True, order=True)
class Grant:
    client: str
    resource: str
    scope: str  # space-separated scope values


def assignments(access: AccessConfig, platform: PlatformConfig) -> set[Assignment]:
    wanted = {Assignment(PLATFORM, group_key(k), "") for k in access.groups}
    if platform.platform_api.operator_role:
        wanted |= {Assignment(PLATFORM, f"user:{o}", "") for o in platform.owners}
    # Every access group may obtain a gateway token; APIM policies decide who reaches which route.
    wanted |= {Assignment(GATEWAY, group_key(k), "") for k in access.groups}
    wanted.add(Assignment(GATEWAY, PLATFORM, FORWARD_ROLE))
    for key, app in access.apps.items():
        if app.is_sso:
            wanted |= {Assignment(app_key(key), group_key(g), "") for g in app.sso_groups}
        else:
            wanted |= {Assignment(PLATFORM, app_key(key), f"LLM.Invoke.{m}") for m in app.llm_models}
            wanted |= {Assignment(PLATFORM, app_key(key), f"MCP.Invoke.{s}") for s in app.mcp_servers}
    return wanted


def grants(access: AccessConfig) -> set[Grant]:
    wanted = {Grant(VDI, PLATFORM, " ".join(sorted(SCOPES))), Grant(PLATFORM, GATEWAY, FORWARD_SCOPE)}
    for key, app in access.apps.items():
        if app.is_sso and app_scopes(app):
            wanted.add(Grant(app_key(key), PLATFORM, " ".join(app_scopes(app))))
    return wanted


# --- APIM --------------------------------------------------------------------------


def named_values(platform: PlatformConfig) -> dict[str, Obj]:
    seed = platform.apim.kill_switch_seed
    return {
        f"namedValues/{KILL_SWITCH['global']}": {"displayName": KILL_SWITCH["global"], "value": seed.global_},
        f"namedValues/{KILL_SWITCH['blocklist']}": {"displayName": KILL_SWITCH["blocklist"], "value": seed.blocklist},
    }


def loggers(tf: TfInputs) -> dict[str, Obj]:
    return {
        f"loggers/{name}": {
            "loggerType": "azureEventHub",
            "description": f"Edge events to {getattr(tf.event_hubs, path)} (logging plan L4).",
            "isBuffered": True,
            "credentials": {
                "name": getattr(tf.event_hubs, path),
                "endpointAddress": tf.event_hubs_endpoint,
                "identityClientId": "SystemAssigned",
            },
        }
        for path, name in LOGGERS.items()
    }


def mcp_backend_url(tf: TfInputs, name: str, backend: str) -> str:
    if backend == GATEWAY_BACKEND:
        if not tf.mcp_gateway_url:
            raise ValueError(f"MCP server {name} uses mcp-gateway, but the gateway stack sets no mcp_gateway_url")
        return f"{tf.mcp_gateway_url}/mcp/{name}"
    return backend


def backends(tf: TfInputs, access: AccessConfig) -> dict[str, Obj]:
    llm_url = f"{tf.mcp_gateway_url}/llm/openai" if tf.mcp_gateway_url else f"{tf.openai_endpoint}/openai"
    llm_text = "mcp-gateway, which calls Azure OpenAI" if tf.mcp_gateway_url else "Azure OpenAI, with APIM's identity"
    result = {
        f"backends/{LLM_BACKEND}": {
            "url": llm_url,
            "protocol": "http",
            "description": f"LLM backend for {tf.environment}: {llm_text}.",
        }
    }
    for name, server in sorted(access.mcp_servers.items()):
        result[f"backends/mcp-{name}"] = {
            "url": mcp_backend_url(tf, name, server.backend),
            "protocol": "http",
            "description": f"MCP server {name} for {tf.environment}, inside the VNet.",
        }
    return result


def apis(tf: TfInputs, access: AccessConfig) -> dict[str, Obj]:
    base = {"protocols": ["https"], "subscriptionRequired": False, "apiRevision": "1"}
    result = {"apis/llm": {**base, "displayName": f"LLM ({tf.environment})", "path": LLM_PATH}}
    for name in sorted(access.mcp_servers):
        result[f"apis/mcp-{name}"] = {
            **base,
            "displayName": f"MCP {name} ({tf.environment})",
            "path": f"{MCP_PATH_PREFIX}/{name}",
        }
    return result


def operations(access: AccessConfig) -> dict[str, Obj]:
    result: dict[str, Obj] = {}
    for op, (template, name) in LLM_OPERATIONS.items():
        params = (
            [{"name": "deployment-id", "type": "string", "required": True}] if "{deployment-id}" in template else []
        )
        result[f"apis/llm/operations/{op}"] = {
            "displayName": name,
            "method": "POST",
            "urlTemplate": template,
            "templateParameters": params,
        }
    for name in sorted(access.mcp_servers):
        for method in ("POST", "GET"):
            result[f"apis/mcp-{name}/operations/all-{method.lower()}"] = {
                "displayName": f"{method} any path",
                "method": method,
                "urlTemplate": "/*",
                "templateParameters": [],
            }
    return result
