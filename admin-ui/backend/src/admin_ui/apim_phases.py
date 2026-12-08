"""APIM phases. Every API is created without operations, then gets its policy, then
its operations, so no route is ever open without a policy.

APIM reformats policy XML when it stores it, so a policy is compared by a digest
of the rendered template, kept as a comment inside the policy itself.
"""

import re
from functools import partial

from admin_ui import desired as d
from admin_ui.config import AccessConfig
from admin_ui.engine import Change, Ctx, differences, payload_digest
from admin_ui.ports import Obj
from admin_ui.render import FRAGMENT, edge_fragment, llm_policy, mcp_policy, model_grants, policy_digest

STAMP = re.compile(r"<!--\s*admin-ui sha256=([0-9a-f]{64})\s*-->")
MANAGED_PREFIX = "mcp-"


def _root_start_end(xml: str) -> int:
    """Index just after the root element's start tag, past any leading comments or declarations."""
    pos = 0
    while True:
        pos = len(xml) - len(xml[pos:].lstrip())
        if xml.startswith("<!--", pos):
            pos = xml.index("-->", pos) + 3
        elif xml.startswith("<?", pos):
            pos = xml.index("?>", pos) + 2
        else:
            break
    if not xml.startswith("<", pos):
        raise ValueError("policy has no root element")
    return xml.index(">", pos) + 1


def stamp(xml: str) -> str:
    """The policy with its digest as a comment just inside the root element."""
    digest = policy_digest(xml)
    end = _root_start_end(xml)
    return f"{xml[:end]}\n  <!-- admin-ui sha256={digest} -->{xml[end:]}"


def stamped_digest(xml: str | None) -> str | None:
    match = STAMP.search(xml or "")
    return match.group(1) if match else None


def _put(ctx: Ctx, kind: str, path: str, body: Obj, live: Obj | None, create_only: bool = False) -> list[Change]:
    apim = ctx.apim
    if live is None:
        return [
            Change(
                kind,
                path,
                "create",
                "",
                run=lambda: apim.put(path, body),
                undo=lambda _obj: apim.delete(path),
                digest=payload_digest(body),
            )
        ]
    if create_only:
        return []
    changed = differences(body, live.get("properties") or {})
    if not changed:
        return []
    return [
        Change(
            kind,
            path,
            "update",
            "fields " + ", ".join(changed),
            run=lambda: apim.put(path, body),
            digest=payload_digest(body),
        )
    ]


def _live(ctx: Ctx, collection: str) -> dict[str, Obj]:
    return {f"{collection}/{item['name']}": item for item in ctx.apim.list(collection)}


def base(ctx: Ctx) -> list[Change]:
    """Kill-switch named values (created once, values then belong to operators), loggers, edge-event fragment."""
    changes: list[Change] = []
    named = _live(ctx, "namedValues")
    for path, body in d.named_values(ctx.platform).items():
        changes += _put(ctx, "apim_named_value", path, body, named.get(path), create_only=True)
    loggers = _live(ctx, "loggers")
    for path, body in d.loggers(ctx.tf).items():
        # Credentials come back masked: compare what is visible, re-send everything on change.
        visible = {k: v for k, v in body.items() if k != "credentials"}
        current = loggers.get(path)
        if current is None or differences(visible, current.get("properties") or {}):
            changes += _put(ctx, "apim_logger", path, body, None if current is None else {"properties": {}})
    xml = stamp(edge_fragment(ctx.tf, ctx.platform))
    path = f"policyFragments/{FRAGMENT}"
    live_xml = ctx.apim.get_policy(path)
    if stamped_digest(live_xml) != stamped_digest(xml):
        apim = ctx.apim
        changes.append(
            Change(
                "apim_policy",
                path,
                "create" if live_xml is None else "update",
                "edge-event fragment",
                run=lambda: apim.put_policy(path, xml),
                undo=(lambda _obj: apim.delete(path)) if live_xml is None else None,
                digest=stamped_digest(xml) or "",
            )
        )
    return changes


def backends(ctx: Ctx) -> list[Change]:
    live = _live(ctx, "backends")
    return [
        c
        for path, body in d.backends(ctx.tf, ctx.access).items()
        for c in _put(ctx, "apim_backend", path, body, live.get(path))
    ]


def apis(ctx: Ctx) -> list[Change]:
    live = _live(ctx, "apis")
    return [
        c
        for path, body in d.apis(ctx.tf, ctx.access).items()
        for c in _put(ctx, "apim_route", path, body, live.get(path))
    ]


def _group_ids(ctx: Ctx, keys: list[str]) -> list[str]:
    return [str(ctx.known(d.group_key(k))["id"]) for k in keys]


def wanted_policies(ctx: Ctx) -> dict[str, str]:
    client_id = str(ctx.known(d.PLATFORM)["appId"])
    access: AccessConfig = ctx.access
    grants = model_grants({m: _group_ids(ctx, cfg.groups) for m, cfg in access.models.items()})
    result = {
        "apis/llm/policies/policy": llm_policy(ctx.tf, ctx.platform, platform_api_client_id=client_id, grants=grants)
    }
    for name, server in sorted(access.mcp_servers.items()):
        result[f"apis/mcp-{name}/policies/policy"] = mcp_policy(
            ctx.tf, ctx.platform, name, platform_api_client_id=client_id, group_ids=_group_ids(ctx, server.groups)
        )
    return {path: stamp(xml) for path, xml in result.items()}


def policies(ctx: Ctx) -> list[Change]:
    changes: list[Change] = []
    apim = ctx.apim
    for path, xml in wanted_policies(ctx).items():
        live_xml = apim.get_policy(path)
        if stamped_digest(live_xml) == stamped_digest(xml):
            continue
        changes.append(
            Change(
                "apim_policy",
                path,
                "create" if live_xml is None else "update",
                "policy from the fixed template",
                run=partial(apim.put_policy, path, xml),
                digest=stamped_digest(xml) or "",
            )
        )
    return changes


def operations(ctx: Ctx) -> list[Change]:
    wanted = d.operations(ctx.access)
    changes: list[Change] = []
    for api in sorted({p.rsplit("/operations/", 1)[0] for p in wanted}):
        live = _live(ctx, f"{api}/operations")
        mine = {p: b for p, b in wanted.items() if p.startswith(f"{api}/operations/")}
        for path, body in mine.items():
            changes += _put(ctx, "apim_operation", path, body, live.get(path))
        apim = ctx.apim
        changes += [
            Change("apim_operation", path, "delete", "not published", run=partial(apim.delete, path))
            for path in sorted(set(live) - set(mine))
        ]
    return changes


def removed(ctx: Ctx) -> list[Change]:
    """MCP APIs and backends of servers no longer in the config (the API takes its operations and policy)."""
    apim = ctx.apim
    keep_apis = set(d.apis(ctx.tf, ctx.access))
    keep_backends = set(d.backends(ctx.tf, ctx.access))
    changes = [
        Change("apim_route", path, "delete", "MCP server removed", run=partial(apim.delete, path))
        for path in sorted(_live(ctx, "apis"))
        if path.startswith(f"apis/{MANAGED_PREFIX}") and path not in keep_apis
    ]
    changes += [
        Change("apim_backend", path, "delete", "MCP server removed", run=partial(apim.delete, path))
        for path in sorted(_live(ctx, "backends"))
        if path.startswith(f"backends/{MANAGED_PREFIX}") and path not in keep_backends
    ]
    return changes


PHASES = (base, backends, apis, policies, operations)
CLEANUP = (removed,)
