"""state/<env>/outputs.json from live Entra and APIM: the IDs deploy.sh, grant_access.py and
the gateway stack's scripts read. IDs and names only. Live Azure is the source of truth,
so this never reads the config files' access lists."""

import re
from typing import Any

from admin_ui.config import PlatformConfig
from admin_ui.desired import DEFAULT_ROLE, MANAGED_TAG
from admin_ui.inputs import TfInputs
from admin_ui.policy_forms import parse_policy
from admin_ui.ports import Apim, Directory
from admin_ui.render import KILL_SWITCH, LLM_PATH, MCP_PATH_PREFIX

OWNER_NOTE = re.compile(r"Owner: (\S+@\S+?)\.?(?=\s|$)")


def _app(directory: Directory, name: str) -> dict[str, Any]:
    app = directory.find_app(name)
    if app is None:
        raise RuntimeError(f"application {name} does not exist")
    return app


def _routes(apim: Apim) -> tuple[dict[str, Any], dict[str, list[str]], int, int]:
    """(MCP servers, model -> group IDs, MCP calls/min, LLM tokens/min) from the live policies."""
    backends = {b["name"]: (b.get("properties") or {}).get("url", "") for b in apim.list("backends")}
    servers: dict[str, Any] = {}
    calls, tokens = 0, 0
    for api in apim.list("apis"):
        name = api["name"]
        if not name.startswith("mcp-"):
            continue
        mode, form = parse_policy(apim.get_policy(f"apis/{name}/policies/policy"), name)
        server = name.removeprefix("mcp-")
        group_ids = sorted(form.mcp.group_ids) if form and form.mcp else []
        calls = calls or (form.mcp.calls_per_minute if form and form.mcp else 0)
        servers[server] = {
            "backend_url": backends.get(name, ""),
            "path": f"{MCP_PATH_PREFIX}/{server}",
            "group_ids": group_ids,
            "policy": mode,
        }
    _mode, llm = parse_policy(apim.get_policy("apis/llm/policies/policy"), "llm")
    models = {m: sorted(g) for m, g in (llm.llm.model_groups.items() if llm and llm.llm else [])}
    tokens = llm.llm.tokens_per_minute if llm and llm.llm else 0
    return servers, models, calls, tokens


def _apps(directory: Directory, base: set[str], group_ids: set[str]) -> tuple[dict[str, Any], dict[str, list[str]]]:
    """(caller apps, group ID -> SSO apps it may sign in to)."""
    apps: dict[str, Any] = {}
    sso: dict[str, list[str]] = {}
    for app in directory.managed_apps(MANAGED_TAG):
        name = app["displayName"]
        if name in base:
            continue
        full = directory.find_app_by_client_id(app["appId"]) or app
        redirects = (full.get("web") or {}).get("redirectUris") or []
        note = OWNER_NOTE.search(full.get("notes") or "")
        apps[name] = {
            "name": name,
            "client_id": app["appId"],
            "owner": note.group(1) if note else "",
            "kind": "sso" if redirects else "background",
        }
        sp = directory.find_sp(app["appId"])
        for assignment in directory.assignments(sp["id"]) if sp else []:
            if assignment["principalId"] in group_ids and assignment["appRoleId"] == DEFAULT_ROLE:
                sso.setdefault(assignment["principalId"], []).append(name)
    return apps, sso


def build_live_outputs(tf: TfInputs, platform: PlatformConfig, directory: Directory, apim: Apim) -> dict[str, Any]:
    names = tf.entra_names
    prefix = f"{names.res_group_prefix}-"
    live_groups = {g["displayName"].removeprefix(prefix): g for g in directory.groups_with_prefix(prefix)}
    servers, models, calls, tokens = _routes(apim)
    apps, sso = _apps(
        directory,
        {names.platform_api, names.mcp_gateway_api, names.vdi_client},
        {g["id"] for g in live_groups.values()},
    )
    groups = {
        key: {
            "display_name": g["displayName"],
            "object_id": g["id"],
            "description": g.get("description") or "",
            "llm_models": sorted(m for m, ids in models.items() if g["id"] in ids),
            "mcp_servers": sorted(s for s, v in servers.items() if g["id"] in v["group_ids"]),
            "sso_apps": sorted(sso.get(g["id"], [])),
        }
        for key, g in sorted(live_groups.items())
    }
    return {
        "environment": tf.environment,
        "tenant_id": tf.tenant_id,
        "platform_api": {
            "client_id": _app(directory, names.platform_api)["appId"],
            "identifier_uri": names.platform_api_uri,
        },
        "gateway_api": {
            "client_id": _app(directory, names.mcp_gateway_api)["appId"],
            "identifier_uri": names.mcp_gateway_api_uri,
        },
        "vdi_client_id": _app(directory, names.vdi_client)["appId"],
        "groups": groups,
        "mcp_servers": {k: {kk: vv for kk, vv in v.items() if kk != "policy"} for k, v in sorted(servers.items())},
        "models": {m: {"group_ids": ids} for m, ids in sorted(models.items())},
        "apps": dict(sorted(apps.items())),
        "kill_switch": dict(KILL_SWITCH),
        "rate_limits": {
            "llm_tokens_per_minute": tokens or platform.apim.llm_tokens_per_minute,
            "mcp_calls_per_minute": calls or platform.apim.mcp_calls_per_minute,
        },
        "llm_path": LLM_PATH,
    }
