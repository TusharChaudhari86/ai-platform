"""state/<env>/outputs.json: the IDs other tools need after an apply (deploy.sh,
grant_access.py, the gateway stack's test scripts). IDs and names only. The
contract is documented in admin-ui/README.md."""

import json
import os
from pathlib import Path
from typing import Any

from admin_ui import desired as d
from admin_ui.config import AccessConfig, PlatformConfig
from admin_ui.inputs import TfInputs
from admin_ui.ports import Directory
from admin_ui.render import KILL_SWITCH, LLM_PATH, MCP_PATH_PREFIX


def _app(directory: Directory, unique_name: str) -> dict[str, Any]:
    app = directory.find_app(unique_name)
    if app is None:
        raise RuntimeError(f"application {unique_name} does not exist yet; apply first")
    return app


def build_outputs(tf: TfInputs, platform: PlatformConfig, access: AccessConfig, directory: Directory) -> dict[str, Any]:
    names = tf.entra_names
    platform_app = _app(directory, names.platform_api)
    gateway_app = _app(directory, names.mcp_gateway_api)
    vdi = _app(directory, names.vdi_client)
    live_groups = {g["displayName"]: g for g in directory.groups_with_prefix(f"{names.res_group_prefix}-")}
    group_ids = {k: live_groups[tf.group_name(k)]["id"] for k in access.groups if tf.group_name(k) in live_groups}

    groups: dict[str, Any] = {}
    for key, group in access.groups.items():
        models, servers, sso = d.granted(access, key)
        groups[key] = {
            "display_name": tf.group_name(key),
            "object_id": group_ids.get(key),
            "description": group.description,
            "llm_models": models,
            "mcp_servers": servers,
            "sso_apps": sso,
        }
    apps: dict[str, Any] = {}
    for key, app in access.apps.items():
        client_id = app.client_id or (directory.find_app(app.name) or {}).get("appId")
        apps[key] = {
            "name": app.name,
            "client_id": client_id,
            "owner": app.owner,
            "kind": "sso" if app.is_sso else "background",
        }
    return {
        "environment": tf.environment,
        "tenant_id": tf.tenant_id,
        "platform_api": {"client_id": platform_app["appId"], "identifier_uri": names.platform_api_uri},
        "gateway_api": {"client_id": gateway_app["appId"], "identifier_uri": names.mcp_gateway_api_uri},
        "vdi_client_id": vdi["appId"],
        "groups": groups,
        "mcp_servers": {
            name: {
                "backend_url": d.mcp_backend_url(tf, name, server.backend),
                "path": f"{MCP_PATH_PREFIX}/{name}",
                "group_ids": sorted(group_ids[g] for g in server.groups if g in group_ids),
            }
            for name, server in sorted(access.mcp_servers.items())
        },
        "models": {
            name: {"group_ids": sorted(group_ids[g] for g in model.groups if g in group_ids)}
            for name, model in sorted(access.models.items())
        },
        "apps": apps,
        "kill_switch": dict(KILL_SWITCH),
        "rate_limits": {
            "llm_tokens_per_minute": platform.apim.llm_tokens_per_minute,
            "mcp_calls_per_minute": platform.apim.mcp_calls_per_minute,
        },
        "llm_path": LLM_PATH,
    }


def write_private_json(path: Path, data: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(data, indent=1, sort_keys=True))
    os.chmod(tmp, 0o600)
    os.replace(tmp, path)
