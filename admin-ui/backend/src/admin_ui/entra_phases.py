"""Entra phases, in the order apply runs them. Each returns the changes it needs; a
change only writes when apply calls its run()."""

from functools import partial

from admin_ui import desired as d
from admin_ui.config import ConfigError
from admin_ui.engine import Change, Ctx, differences, is_new, payload_digest
from admin_ui.ports import Obj

BASE_APPS = (d.PLATFORM, d.GATEWAY, d.VDI)


def sp_key(key: str) -> str:
    return f"sp:{key}"


def _unique_name(ctx: Ctx, key: str) -> str:
    names = ctx.tf.entra_names
    return {d.PLATFORM: names.platform_api, d.GATEWAY: names.mcp_gateway_api, d.VDI: names.vdi_client}[key]


def _base_body(ctx: Ctx, key: str, live: Obj | None) -> Obj:
    if key == d.PLATFORM:
        return d.platform_api_body(ctx.tf, ctx.platform, ctx.access, (live or {}).get("appRoles") or [])
    if key == d.GATEWAY:
        return d.gateway_api_body(ctx.tf, ctx.platform)
    return d.vdi_client_body(ctx.tf, ctx.known(d.PLATFORM)["appId"])


def _upsert_app(ctx: Ctx, key: str, unique_name: str, body: Obj, live: Obj | None) -> list[Change]:
    directory = ctx.directory
    if live is None:
        return [
            Change(
                "app",
                unique_name,
                "create",
                "new application registration",
                run=lambda: directory.upsert_app(unique_name, body),
                undo=lambda obj: directory.delete_app(obj["id"]) if obj else None,
                record=key,
                digest=payload_digest(body),
            )
        ]
    ctx.remember(key, live)
    changed = differences(body, live)
    if not changed:
        return []
    disabling = [r["value"] for r in body.get("appRoles", []) if not r["isEnabled"] and _enabled(live, r["id"])]
    detail = f"disable roles {', '.join(disabling)}; " if disabling else ""
    return [
        Change(
            "app",
            unique_name,
            "update",
            detail + "fields " + ", ".join(changed),
            run=lambda: directory.update_app(live["id"], body),
            digest=payload_digest(body),
        )
    ]


def _enabled(live: Obj, role_id: str) -> bool:
    return any(r["id"] == role_id and r.get("isEnabled") for r in live.get("appRoles") or [])


def _base_app(ctx: Ctx, key: str) -> list[Change]:
    name = _unique_name(ctx, key)
    live = ctx.directory.find_app(name)
    return _upsert_app(ctx, key, name, _base_body(ctx, key, live), live)


def apis_apps(ctx: Ctx) -> list[Change]:
    """The platform API and the mcp-gateway API."""
    return [*_base_app(ctx, d.PLATFORM), *_base_app(ctx, d.GATEWAY)]


def vdi_app(ctx: Ctx) -> list[Change]:
    """After the platform API: its body names the platform API's client ID."""
    return _base_app(ctx, d.VDI)


def _service_principal(ctx: Ctx, key: str, name: str, assignment_required: bool) -> list[Change]:
    app_id = ctx.known(key)["appId"]
    live = None if is_new(app_id) else ctx.directory.find_sp(app_id)
    body = {"appRoleAssignmentRequired": assignment_required, "tags": [d.MANAGED_TAG]}
    if live is None:
        directory = ctx.directory
        return [
            Change(
                "service_principal",
                name,
                "create",
                f"assignment required: {assignment_required}",
                run=lambda: directory.upsert_sp(ctx.known(key)["appId"], body),
                record=sp_key(key),
                digest=payload_digest(body),
            )
        ]
    ctx.remember(sp_key(key), live)
    if not differences(body, live):
        return []
    directory = ctx.directory
    return [
        Change(
            "service_principal",
            name,
            "update",
            f"assignment required: {assignment_required}",
            run=lambda: directory.upsert_sp(app_id, body),
            digest=payload_digest(body),
        )
    ]


def base_service_principals(ctx: Ctx) -> list[Change]:
    required = {d.PLATFORM: True, d.GATEWAY: True, d.VDI: False}
    return [c for key in BASE_APPS for c in _service_principal(ctx, key, _unique_name(ctx, key), required[key])]


def pre_authorizations(ctx: Ctx) -> list[Change]:
    wanted = {
        d.PLATFORM: d.platform_preauth(ctx.tf, ctx.platform),
        d.GATEWAY: d.gateway_preauth(ctx.tf, ctx.known(d.PLATFORM)["appId"]),
    }
    changes: list[Change] = []
    for key, preauth in wanted.items():
        ids = ctx.known(key)
        live = None if is_new(ids["id"]) else ctx.directory.find_app(_unique_name(ctx, key))
        live_preauth = ((live or {}).get("api") or {}).get("preAuthorizedApplications") or []
        if live is not None and not differences(preauth, live_preauth) and len(preauth) == len(live_preauth):
            continue
        if live is None and not preauth:
            continue
        base = _base_body(ctx, key, live)["api"]
        api = {**base, "preAuthorizedApplications": preauth}
        clients = ", ".join(p["appId"] for p in preauth) or "none"
        changes.append(
            Change(
                "app",
                _unique_name(ctx, key),
                "update",
                f"pre-authorized clients: {clients}",
                run=partial(_update_app_by_key, ctx, key, {"api": api}),
                digest=payload_digest(api),
            )
        )
    return changes


def token_exchange(ctx: Ctx) -> list[Change]:
    body = d.token_exchange_credential(ctx.tf)
    app = ctx.known(d.PLATFORM)
    live = [] if is_new(app["id"]) else ctx.directory.credentials(app["id"])
    existing = next((c for c in live if c.get("name") == body["name"]), None)
    if existing and not differences(body, existing):
        return []
    directory = ctx.directory
    existing_id = existing["id"] if existing else None
    return [
        Change(
            "federated_credential",
            body["name"],
            "update" if existing else "create",
            f"trusts APIM identity {body['subject']}",
            run=lambda: directory.put_credential(ctx.known(d.PLATFORM)["id"], body, existing_id),
            digest=payload_digest(body),
        )
    ]


def groups(ctx: Ctx) -> list[Change]:
    live = {g["displayName"]: g for g in ctx.directory.groups_with_prefix(f"{ctx.tf.entra_names.res_group_prefix}-")}
    changes: list[Change] = []
    directory = ctx.directory
    owners = [f"https://graph.microsoft.com/v1.0/directoryObjects/{o}" for o in ctx.platform.owners]
    for key in sorted(ctx.access.groups):
        body = d.group_body(ctx.tf, ctx.access, key)
        current = live.get(body["displayName"])
        if current is None:
            # The digest covers exactly what is written, owners included.
            payload = {**body, "owners@odata.bind": owners}
            changes.append(
                Change(
                    "group",
                    body["displayName"],
                    "create",
                    "security group",
                    run=partial(directory.create_group, payload),
                    undo=lambda obj: directory.delete_group(obj["id"]) if obj else None,
                    record=d.group_key(key),
                    digest=payload_digest(payload),
                )
            )
            continue
        ctx.remember(d.group_key(key), current)
        if current.get("description") != body["description"]:
            patch = {"description": body["description"]}
            changes.append(
                Change(
                    "group",
                    body["displayName"],
                    "update",
                    "description",
                    run=partial(directory.update_group, current["id"], patch),
                    digest=payload_digest(patch),
                )
            )
    return changes


def caller_apps(ctx: Ctx) -> list[Change]:
    changes: list[Change] = []
    platform_app_id = ctx.known(d.PLATFORM)["appId"]
    for key, app in sorted(ctx.access.apps.items()):
        ref = d.app_key(key)
        if app.client_id:
            live = ctx.directory.find_app_by_client_id(app.client_id)
            if live is None:
                raise ConfigError(f"app {key}: no application registration with client ID {app.client_id}")
            ctx.remember(ref, live)
            sp = ctx.directory.find_sp(app.client_id)
            if sp is None:
                raise ConfigError(f"app {key}: client ID {app.client_id} has no service principal in this tenant")
            ctx.remember(sp_key(ref), sp)
            continue
        live = ctx.directory.find_app(app.name)
        changes += _upsert_app(ctx, ref, app.name, d.caller_app_body(ctx.tf, key, app, platform_app_id), live)
        # Sign-in needs no assignment: APIM checks the user's groups (or the app's roles) on every call.
        changes += _service_principal(ctx, ref, app.name, False)
    return changes


def owners(ctx: Ctx) -> list[Change]:
    """Configured owners are added; other owners are left alone (never lock operators out)."""
    managed = [k for k in BASE_APPS] + [
        d.app_key(k) for k, a in sorted(ctx.access.apps.items()) if a.create_registration
    ]
    changes: list[Change] = []
    directory = ctx.directory
    for key in managed:
        for collection, ref in (("applications", key), ("servicePrincipals", sp_key(key))):
            object_id = ctx.known(ref)["id"]
            have = set() if is_new(object_id) else directory.owners(collection, object_id)
            for owner in sorted(set(ctx.platform.owners) - have):
                changes.append(
                    Change(
                        "owner",
                        f"{key} ({collection})",
                        "create",
                        f"owner {owner}",
                        run=partial(_add_owner, ctx, collection, ref, owner),
                    )
                )
    return changes


# --- deferred writes: IDs are looked up when the change runs, after earlier creations ---


def _update_app_by_key(ctx: Ctx, key: str, body: Obj) -> None:
    ctx.directory.update_app(ctx.known(key)["id"], body)


def _add_owner(ctx: Ctx, collection: str, ref: str, owner: str) -> None:
    ctx.directory.add_owner(collection, ctx.known(ref)["id"], owner)


def _assign(ctx: Ctx, resource: str, assignment: d.Assignment) -> Obj:
    sp = ctx.known(sp_key(resource))["id"]
    return ctx.directory.assign(sp, _principal_id(ctx, assignment.principal), _role_id(ctx, assignment))


def _unassign_created(ctx: Ctx, resource: str, created: Obj | None) -> None:
    if created:
        ctx.directory.unassign(ctx.known(sp_key(resource))["id"], created["id"])


def _create_grant(ctx: Ctx, grant: d.Grant) -> Obj:
    client, resource = ctx.known(sp_key(grant.client))["id"], ctx.known(sp_key(grant.resource))["id"]
    return ctx.directory.create_grant(client, resource, grant.scope)


def _add_member(ctx: Ctx, key: str, user_id: str) -> None:
    ctx.directory.add_member(ctx.known(d.group_key(key))["id"], user_id)


# --- assignments, grants and members -------------------------------------------------


def _resource_uri(ctx: Ctx, resource: str) -> str:
    names = ctx.tf.entra_names
    return names.platform_api_uri if resource == d.PLATFORM else names.mcp_gateway_api_uri


def _principal_id(ctx: Ctx, principal: str) -> str:
    if principal.startswith("user:"):
        return principal.removeprefix("user:")
    if principal.startswith("group:"):
        return str(ctx.known(principal)["id"])
    return str(ctx.known(sp_key(principal))["id"])


def _role_id(ctx: Ctx, assignment: d.Assignment) -> str:
    if not assignment.role:
        return d.DEFAULT_ROLE
    return d.object_id(_resource_uri(ctx, assignment.resource), "role", assignment.role)


def role_assignments(ctx: Ctx) -> list[Change]:
    wanted = sorted(d.assignments(ctx.access, ctx.platform))
    resources = sorted({a.resource for a in wanted} | {d.PLATFORM, d.GATEWAY})
    changes: list[Change] = []
    directory = ctx.directory
    for resource in resources:
        sp = ctx.known(sp_key(resource))["id"]
        live = [] if is_new(sp) else directory.assignments(sp)
        have = {(a["principalId"], a["appRoleId"]): a for a in live}
        mine = {(_principal_id(ctx, a.principal), _role_id(ctx, a)): a for a in wanted if a.resource == resource}
        for (principal_id, role_id), a in mine.items():
            if (principal_id, role_id) in have:
                continue
            changes.append(
                Change(
                    "app_role_assignment",
                    f"{resource} -> {a.principal}",
                    "create",
                    a.role or "default role",
                    run=partial(_assign, ctx, resource, a),
                    undo=partial(_unassign_created, ctx, resource),
                )
            )
        for pair, existing in have.items():
            if pair not in mine:
                changes.append(
                    Change(
                        "app_role_assignment",
                        f"{resource} -> {existing.get('principalDisplayName') or existing['principalId']}",
                        "delete",
                        "not in the config",
                        run=partial(directory.unassign, sp, existing["id"]),
                    )
                )
    return changes


def delegated_grants(ctx: Ctx) -> list[Change]:
    wanted = sorted(d.grants(ctx.access))
    resources = {ctx.known(sp_key(r))["id"]: r for r in (d.PLATFORM, d.GATEWAY)}
    changes: list[Change] = []
    directory = ctx.directory
    for client in sorted({g.client for g in wanted}):
        client_sp = ctx.known(sp_key(client))["id"]
        live = [] if is_new(client_sp) else [g for g in directory.grants(client_sp) if g["resourceId"] in resources]
        mine = {ctx.known(sp_key(g.resource))["id"]: g for g in wanted if g.client == client}
        for resource_id, grant in mine.items():
            current = next((g for g in live if g["resourceId"] == resource_id), None)
            if current is None:
                changes.append(
                    Change(
                        "delegated_grant",
                        f"{client} -> {grant.resource}",
                        "create",
                        f"admin consent: {grant.scope}",
                        run=partial(_create_grant, ctx, grant),
                    )
                )
            elif sorted(current["scope"].split()) != sorted(grant.scope.split()):
                changes.append(
                    Change(
                        "delegated_grant",
                        f"{client} -> {grant.resource}",
                        "update",
                        f"scopes {current['scope'].strip()} -> {grant.scope}",
                        run=partial(directory.update_grant, current["id"], grant.scope),
                    )
                )
        for g in live:
            if g["resourceId"] not in mine:
                changes.append(
                    Change(
                        "delegated_grant",
                        f"{client} -> {resources[g['resourceId']]}",
                        "delete",
                        "not in the config",
                        run=partial(directory.delete_grant, g["id"]),
                    )
                )
    return changes


def members(ctx: Ctx) -> list[Change]:
    changes: list[Change] = []
    directory = ctx.directory
    for key, group in sorted(ctx.access.groups.items()):
        wanted: dict[str, str] = {}
        for member in group.members:
            user = directory.resolve_user(member)
            if user is None:
                raise ConfigError(f"group {key}: no user {member} in this tenant")
            wanted[user["id"]] = member
        gid = ctx.known(d.group_key(key))["id"]
        have = {} if is_new(gid) else {m["id"]: m.get("userPrincipalName") or m["id"] for m in directory.members(gid)}
        name = ctx.tf.group_name(key)
        for uid in sorted(set(wanted) - set(have)):
            changes.append(
                Change(
                    "group_member",
                    f"{name} + {wanted[uid]}",
                    "create",
                    "add member",
                    run=partial(_add_member, ctx, key, uid),
                )
            )
        for uid in sorted(set(have) - set(wanted)):
            changes.append(
                Change(
                    "group_member",
                    f"{name} - {have[uid]}",
                    "delete",
                    "not in the config",
                    run=partial(directory.remove_member, gid, uid),
                )
            )
    return changes


# --- removals, last ------------------------------------------------------------------


def removed_apps_and_groups(ctx: Ctx) -> list[Change]:
    directory = ctx.directory
    keep_apps = {_unique_name(ctx, k) for k in BASE_APPS} | {a.name for a in ctx.access.apps.values()}
    changes = [
        Change(
            "app",
            app["displayName"],
            "delete",
            "managed by the admin UI and no longer in the config",
            run=partial(directory.delete_app, app["id"]),
        )
        for app in directory.managed_apps(d.MANAGED_TAG)
        if app["displayName"] not in keep_apps
    ]
    keep_groups = {ctx.tf.group_name(k) for k in ctx.access.groups}
    prefix = f"{ctx.tf.entra_names.res_group_prefix}-"
    changes += [
        Change(
            "group",
            g["displayName"],
            "delete",
            "no longer in the config (restorable for 30 days)",
            run=partial(directory.delete_group, g["id"]),
        )
        for g in directory.groups_with_prefix(prefix)
        if g["displayName"] not in keep_groups
    ]
    return changes


def removed_roles(ctx: Ctx) -> list[Change]:
    """Roles no longer wanted were disabled by apis_apps; now they can be removed."""
    app = ctx.known(d.PLATFORM)
    live = None if is_new(app["id"]) else ctx.directory.find_app(ctx.tf.entra_names.platform_api)
    if live is None:
        return []
    wanted = {r["value"] for r in d.platform_roles(ctx.tf, ctx.access, []) if r["value"]}
    leaving = [r for r in live.get("appRoles") or [] if r["value"] not in wanted]
    if not leaving:
        return []
    directory = ctx.directory

    def remove() -> None:
        current = directory.find_app(ctx.tf.entra_names.platform_api) or {}
        kept = [r for r in current.get("appRoles") or [] if r["value"] in wanted or r.get("isEnabled")]
        directory.update_app(current["id"], {"appRoles": kept})

    return [
        Change(
            "app_role",
            f"{ctx.tf.entra_names.platform_api} {r['value']}",
            "delete",
            "disabled, then removed",
            run=remove if i == 0 else (lambda: None),
        )
        for i, r in enumerate(leaving)
    ]


PHASES = (
    apis_apps,
    vdi_app,
    base_service_principals,
    pre_authorizations,
    token_exchange,
    groups,
    caller_apps,
    owners,
    role_assignments,
    delegated_grants,
    members,
)
CLEANUP = (removed_apps_and_groups, removed_roles)
