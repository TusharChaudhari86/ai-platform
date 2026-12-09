"""In-memory Entra and APIM that enforce the rules the real services enforce and the engine must respect."""

import itertools
from dataclasses import dataclass, field
from typing import Any

import defusedxml.ElementTree as ET

Obj = dict[str, Any]
_counter = itertools.count(1)


def new_id() -> str:
    return f"00000000-0000-0000-0000-{next(_counter):012d}"


class GraphRuleError(RuntimeError):
    """What Graph would answer with 400."""


@dataclass
class FakeDirectory:
    apps: dict[str, Obj] = field(default_factory=dict)  # object id -> app
    sps: dict[str, Obj] = field(default_factory=dict)  # object id -> service principal
    groups: dict[str, Obj] = field(default_factory=dict)
    group_members: dict[str, set[str]] = field(default_factory=dict)
    users: dict[str, Obj] = field(default_factory=dict)  # upn -> user
    owner_sets: dict[tuple[str, str], set[str]] = field(default_factory=dict)
    role_assignments: dict[str, list[Obj]] = field(default_factory=dict)  # resource sp id -> assignments
    permission_grants: list[Obj] = field(default_factory=list)
    fics: dict[str, list[Obj]] = field(default_factory=dict)
    fail_on: str = ""  # method name to fail, for compensation tests
    calls: list[str] = field(default_factory=list)

    def _call(self, name: str) -> None:
        self.calls.append(name)
        if name == self.fail_on:
            raise RuntimeError(f"injected failure in {name}")

    def add_user(self, upn: str) -> Obj:
        user = {"id": new_id(), "userPrincipalName": upn}
        self.users[upn] = user
        return user

    # applications
    def find_app(self, unique_name: str) -> Obj | None:
        return next((a for a in self.apps.values() if a.get("uniqueName") == unique_name), None)

    def find_app_by_client_id(self, client_id: str) -> Obj | None:
        return next((a for a in self.apps.values() if a["appId"] == client_id), None)

    def _check_roles(self, app: Obj, body: Obj) -> None:
        if "appRoles" not in body:
            return
        kept = {r["id"] for r in body["appRoles"]}
        for role in app.get("appRoles") or []:
            if role["id"] not in kept and role.get("isEnabled"):
                raise GraphRuleError(f"cannot delete enabled role {role['value']}; disable it first")

    def upsert_app(self, unique_name: str, body: Obj) -> Obj:
        self._call("upsert_app")
        app = self.find_app(unique_name)
        if app is None:
            app = {"id": new_id(), "appId": new_id(), "uniqueName": unique_name}
            self.apps[app["id"]] = app
        self._check_roles(app, body)
        app.update(body)
        return dict(app)

    def update_app(self, object_id: str, body: Obj) -> None:
        self._call("update_app")
        app = self.apps[object_id]
        self._check_roles(app, body)
        app.update(body)

    def delete_app(self, object_id: str) -> None:
        self._call("delete_app")
        app = self.apps.pop(object_id)
        for sp_id in [i for i, sp in self.sps.items() if sp["appId"] == app["appId"]]:
            del self.sps[sp_id]

    def managed_apps(self, tag: str) -> list[Obj]:
        return [dict(a) for a in self.apps.values() if tag in (a.get("tags") or [])]

    # service principals
    def find_sp(self, app_id: str) -> Obj | None:
        return next((sp for sp in self.sps.values() if sp["appId"] == app_id), None)

    def upsert_sp(self, app_id: str, body: Obj) -> Obj:
        self._call("upsert_sp")
        if not any(a["appId"] == app_id for a in self.apps.values()):
            raise GraphRuleError(f"no application {app_id}")
        sp = self.find_sp(app_id)
        if sp is None:
            sp = {"id": new_id(), "appId": app_id}
            self.sps[sp["id"]] = sp
        sp.update(body)
        return dict(sp)

    def owners(self, collection: str, object_id: str) -> set[str]:
        return set(self.owner_sets.get((collection, object_id), set()))

    def add_owner(self, collection: str, object_id: str, owner_id: str) -> None:
        self._call("add_owner")
        self.owner_sets.setdefault((collection, object_id), set()).add(owner_id)

    # groups
    def groups_with_prefix(self, prefix: str) -> list[Obj]:
        return [dict(g) for g in self.groups.values() if g["displayName"].startswith(prefix)]

    def create_group(self, body: Obj) -> Obj:
        self._call("create_group")
        group = {k: v for k, v in body.items() if not k.endswith("@odata.bind")} | {"id": new_id()}
        self.groups[group["id"]] = group
        self.group_members[group["id"]] = set()
        return dict(group)

    def update_group(self, object_id: str, body: Obj) -> None:
        self._call("update_group")
        self.groups[object_id].update(body)

    def delete_group(self, object_id: str) -> None:
        self._call("delete_group")
        del self.groups[object_id]
        for assignments in self.role_assignments.values():
            assignments[:] = [a for a in assignments if a["principalId"] != object_id]

    def members(self, group_id: str) -> list[Obj]:
        by_id = {u["id"]: u for u in self.users.values()}
        return [by_id.get(m, {"id": m}) for m in sorted(self.group_members[group_id])]

    def add_member(self, group_id: str, user_id: str) -> None:
        self._call("add_member")
        self.group_members[group_id].add(user_id)

    def remove_member(self, group_id: str, user_id: str) -> None:
        self._call("remove_member")
        self.group_members[group_id].discard(user_id)

    def resolve_user(self, upn_or_id: str) -> Obj | None:
        return self.users.get(upn_or_id) or next((u for u in self.users.values() if u["id"] == upn_or_id), None)

    # assignments
    def assignments(self, resource_sp_id: str) -> list[Obj]:
        return [dict(a) for a in self.role_assignments.get(resource_sp_id, [])]

    def assign(self, resource_sp_id: str, principal_id: str, app_role_id: str) -> Obj:
        self._call("assign")
        sp = self.sps[resource_sp_id]
        app = self.find_app_by_client_id(sp["appId"]) or {}
        roles = {r["id"] for r in app.get("appRoles") or [] if r.get("isEnabled")}
        if app_role_id != "00000000-0000-0000-0000-000000000000" and app_role_id not in roles:
            raise GraphRuleError(f"role {app_role_id} is not an enabled role of {app.get('displayName')}")
        if principal_id.startswith("new:"):
            raise GraphRuleError(f"placeholder principal {principal_id}")
        assignment = {
            "id": new_id(),
            "principalId": principal_id,
            "appRoleId": app_role_id,
            "resourceId": resource_sp_id,
        }
        self.role_assignments.setdefault(resource_sp_id, []).append(assignment)
        return dict(assignment)

    def unassign(self, resource_sp_id: str, assignment_id: str) -> None:
        self._call("unassign")
        self.role_assignments[resource_sp_id] = [
            a for a in self.role_assignments[resource_sp_id] if a["id"] != assignment_id
        ]

    # delegated grants
    def grants(self, client_sp_id: str) -> list[Obj]:
        return [dict(g) for g in self.permission_grants if g["clientId"] == client_sp_id]

    def create_grant(self, client_sp_id: str, resource_sp_id: str, scope: str) -> Obj:
        self._call("create_grant")
        grant = {"id": new_id(), "clientId": client_sp_id, "resourceId": resource_sp_id, "scope": scope}
        self.permission_grants.append(grant)
        return dict(grant)

    def update_grant(self, grant_id: str, scope: str) -> None:
        self._call("update_grant")
        next(g for g in self.permission_grants if g["id"] == grant_id)["scope"] = scope

    def delete_grant(self, grant_id: str) -> None:
        self._call("delete_grant")
        self.permission_grants[:] = [g for g in self.permission_grants if g["id"] != grant_id]

    # federated credentials
    def credentials(self, app_object_id: str) -> list[Obj]:
        return [dict(c) for c in self.fics.get(app_object_id, [])]

    def put_credential(self, app_object_id: str, body: Obj, existing_id: str | None) -> Obj:
        self._call("put_credential")
        items = [c for c in self.fics.get(app_object_id, []) if c["id"] != existing_id]
        credential = {**body, "id": existing_id or new_id()}
        self.fics[app_object_id] = [*items, credential]
        return dict(credential)


@dataclass
class FakeApim:
    objects: dict[str, Obj] = field(default_factory=dict)  # path -> {"name", "properties"}
    policy_xml: dict[str, str] = field(default_factory=dict)
    fail_on_path: str = ""
    calls: list[str] = field(default_factory=list)

    def get(self, path: str) -> Obj | None:
        return self.objects.get(path)

    def list(self, collection: str) -> list[Obj]:
        depth = collection.count("/") + 1
        return [o for p, o in self.objects.items() if p.startswith(f"{collection}/") and p.count("/") == depth]

    def put(self, path: str, properties: Obj) -> Obj:
        self.calls.append(f"put {path}")
        if path == self.fail_on_path:
            raise RuntimeError(f"injected failure on {path}")
        parent = path.rsplit("/", 2)[0] if "/operations/" in path else None
        if parent and parent not in self.objects:
            raise RuntimeError(f"no API {parent}")
        obj = {"name": path.rsplit("/", 1)[1], "properties": dict(properties)}
        self.objects[path] = obj
        return obj

    def delete(self, path: str) -> None:
        self.calls.append(f"delete {path}")
        for p in [p for p in self.objects if p == path or p.startswith(f"{path}/")]:
            del self.objects[p]
        for p in [p for p in self.policy_xml if p == path or p.startswith(f"{path}/")]:
            del self.policy_xml[p]

    def get_policy(self, path: str) -> str | None:
        return self.policy_xml.get(path)

    def put_policy(self, path: str, xml: str) -> None:
        self.calls.append(f"policy {path}")
        ET.fromstring(xml)  # APIM refuses XML that does not parse (comments with "--", say)
        if path == self.fail_on_path:
            raise RuntimeError(f"injected failure on {path}")
        api = path.split("/policies/")[0]
        if api.startswith("apis/") and api not in self.objects:
            raise RuntimeError(f"no API {api}")
        if api.startswith("apis/") and path not in self.policy_xml and self.list(f"{api}/operations"):
            raise AssertionError(f"{api} got operations before its policy")
        self.policy_xml[path] = xml
        if path.startswith("policyFragments/"):
            self.objects[path] = {"name": path.split("/", 1)[1], "properties": {"format": "rawxml"}}


def _extend_directory() -> None:
    """Graph calls the live Entra pages use, added to FakeDirectory."""

    def get_app(self: FakeDirectory, object_id: str) -> Obj | None:
        app = self.apps.get(object_id)
        return dict(app) if app else None

    def create_app(self: FakeDirectory, body: Obj) -> Obj:
        self._call("create_app")
        app = {**body, "id": new_id(), "appId": new_id()}
        self.apps[app["id"]] = app
        return dict(app)

    def owner_details(self: FakeDirectory, collection: str, object_id: str) -> list[Obj]:
        by_id = {u["id"]: u for u in self.users.values()}
        return [
            {"id": o, "displayName": by_id.get(o, {}).get("userPrincipalName", o)}
            for o in sorted(self.owners(collection, object_id))
        ]

    def remove_owner(self: FakeDirectory, collection: str, object_id: str, owner_id: str) -> None:
        self._call("remove_owner")
        self.owner_sets.setdefault((collection, object_id), set()).discard(owner_id)

    def add_password(self: FakeDirectory, object_id: str, display_name: str, end: str) -> Obj:
        self._call("add_password")
        credential = {"keyId": new_id(), "displayName": display_name, "endDateTime": end, "hint": "abc"}
        app = self.apps[object_id]
        app["passwordCredentials"] = [*(app.get("passwordCredentials") or []), credential]
        return {**credential, "secretText": f"secret-{credential['keyId']}"}

    def remove_password(self: FakeDirectory, object_id: str, key_id: str) -> None:
        self._call("remove_password")
        app = self.apps[object_id]
        app["passwordCredentials"] = [c for c in app.get("passwordCredentials") or [] if c["keyId"] != key_id]

    def directory_object(self: FakeDirectory, object_id: str) -> Obj | None:
        for user in self.users.values():
            if user["id"] == object_id:
                return {
                    "id": object_id,
                    "displayName": user["userPrincipalName"],
                    "userPrincipalName": user["userPrincipalName"],
                }
        if object_id in self.groups:
            return {"id": object_id, "displayName": self.groups[object_id]["displayName"]}
        sp = self.sps.get(object_id)
        if sp:
            app = self.find_app_by_client_id(sp["appId"]) or {}
            return {"id": object_id, "displayName": app.get("displayName", object_id)}
        return None

    for function in (get_app, create_app, owner_details, remove_owner, add_password, remove_password, directory_object):
        setattr(FakeDirectory, function.__name__, function)


_extend_directory()


@dataclass
class FakeVault:
    secrets: dict[str, str] = field(default_factory=dict)
    fail: bool = False

    def set_secret(self, name: str, value: str, tags: dict[str, str]) -> str:
        if self.fail:
            raise RuntimeError("Key Vault refused the write")
        self.secrets[name] = value
        return f"https://kv.test/secrets/{name}"
