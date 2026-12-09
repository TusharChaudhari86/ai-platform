"""Live Entra management for the portal: app registrations (redirect URIs, API permissions,
exposed API, app roles, owners), enterprise apps (assignment, assignments, admin consent),
client secrets written straight to Key Vault, and access groups (RES) with members.

Live Entra is the source of truth; Plan/Apply no longer manages it. Every write is
validated here and audited (success or failure). Scope and role IDs are derived from
their values (as Terraform did), and existing IDs are kept, so assignments survive edits.
"""

import uuid
from collections.abc import Callable
from dataclasses import dataclass, field
from datetime import UTC, datetime, timedelta
from typing import Annotated, Any, Literal, Protocol

from pydantic import AfterValidator, BaseModel, ConfigDict, Field, StringConstraints

from admin_ui.config import APP_NAME_PATTERN, GROUP_KEY_PATTERN, GUID_PATTERN, _redirect
from admin_ui.desired import DEFAULT_ROLE, MANAGED_TAG
from admin_ui.inputs import TfInputs
from admin_ui.ports import Obj
from admin_ui.vault_client import SecretStore

Audit = Callable[[str, str, str, str, str], None]
GRAPH_APP_ID = "00000003-0000-0000-c000-000000000000"
# Microsoft Graph delegated permissions an app usually needs to sign users in.
GRAPH_SCOPES = {
    "User.Read": "e1fe6dd8-ba31-4d61-89e7-88639da4683d",
    "openid": "37f7f235-527c-4136-accd-4a02d197296e",
    "profile": "14dad69e-099b-42c9-810b-d002981feec1",
    "email": "64a6cdd6-aab1-4aaf-94b8-3cc8405e90d0",
    "offline_access": "7427e0e9-2fba-42fe-b0c0-848c9e6a8182",
}
Value = Annotated[str, StringConstraints(pattern=r"^[A-Za-z0-9._-]{1,120}$")]
Redirect = Annotated[str, AfterValidator(_redirect)]
Guid = Annotated[str, StringConstraints(pattern=GUID_PATTERN)]


class Body(BaseModel):
    model_config = ConfigDict(extra="forbid", frozen=True)


class CreateApp(Body):
    name: Annotated[str, StringConstraints(pattern=APP_NAME_PATTERN)]
    description: str = Field(default="", max_length=500)


class Redirects(Body):
    web: list[Redirect] = Field(default_factory=list)
    spa: list[Redirect] = Field(default_factory=list)
    public: list[Redirect] = Field(default_factory=list)


class Permission(Body):
    api: Literal["platform", "gateway", "graph"]
    type: Literal["Scope", "Role"]
    value: Value


class ScopeSpec(Body):
    value: Value
    name: str = Field(min_length=1, max_length=120)
    description: str = Field(default="", max_length=500)
    admin_only: bool = False


class ExposeApi(Body):
    identifier_uri: Annotated[str, StringConstraints(pattern=r"^api://[A-Za-z0-9._/-]{1,200}$")]
    scopes: list[ScopeSpec] = Field(default_factory=list)


class AppRoleSpec(Body):
    value: Value
    name: str = Field(min_length=1, max_length=120)
    description: str = Field(default="", max_length=500)
    members: Literal["Application", "User", "Both"] = "Application"
    enabled: bool = True


class AssignmentSpec(Body):
    principal_id: Guid
    role: Value | Literal[""] = ""


class SecretRequest(Body):
    display_name: Annotated[str, StringConstraints(pattern=r"^[A-Za-z0-9 ._-]{1,64}$")]
    days: int = Field(default=90, ge=1, le=730)
    vault_secret: Annotated[str, StringConstraints(pattern=r"^[A-Za-z0-9-]{1,127}$")] | None = None


class GroupSpec(Body):
    key: Annotated[str, StringConstraints(pattern=GROUP_KEY_PATTERN)]
    description: str = Field(min_length=1, max_length=900)


class EntraGraph(Protocol):
    def managed_apps(self, tag: str) -> list[Obj]: ...
    def get_app(self, object_id: str) -> Obj | None: ...
    def find_app(self, unique_name: str) -> Obj | None: ...
    def find_app_by_client_id(self, client_id: str) -> Obj | None: ...
    def create_app(self, body: Obj) -> Obj: ...
    def update_app(self, object_id: str, body: Obj) -> None: ...
    def delete_app(self, object_id: str) -> None: ...
    def find_sp(self, app_id: str) -> Obj | None: ...
    def upsert_sp(self, app_id: str, body: Obj) -> Obj: ...
    def owner_details(self, collection: str, object_id: str) -> list[Obj]: ...
    def add_owner(self, collection: str, object_id: str, owner_id: str) -> None: ...
    def remove_owner(self, collection: str, object_id: str, owner_id: str) -> None: ...
    def add_password(self, object_id: str, display_name: str, end: str) -> Obj: ...
    def remove_password(self, object_id: str, key_id: str) -> None: ...
    def assignments(self, resource_sp_id: str) -> list[Obj]: ...
    def assign(self, resource_sp_id: str, principal_id: str, app_role_id: str) -> Obj: ...
    def unassign(self, resource_sp_id: str, assignment_id: str) -> None: ...
    def grants(self, client_sp_id: str) -> list[Obj]: ...
    def create_grant(self, client_sp_id: str, resource_sp_id: str, scope: str) -> Obj: ...
    def update_grant(self, grant_id: str, scope: str) -> None: ...
    def delete_grant(self, grant_id: str) -> None: ...
    def directory_object(self, object_id: str) -> Obj | None: ...
    def groups_with_prefix(self, prefix: str) -> list[Obj]: ...
    def create_group(self, body: Obj) -> Obj: ...
    def update_group(self, object_id: str, body: Obj) -> None: ...
    def delete_group(self, object_id: str) -> None: ...
    def members(self, group_id: str) -> list[Obj]: ...
    def add_member(self, group_id: str, user_id: str) -> None: ...
    def remove_member(self, group_id: str, user_id: str) -> None: ...
    def resolve_user(self, upn_or_id: str) -> Obj | None: ...


def _id(uri: str, kind: str, value: str) -> str:
    return str(uuid.uuid5(uuid.NAMESPACE_URL, f"{uri}/{kind}/{value}"))


@dataclass
class EntraLive:
    graph: EntraGraph
    vault: Callable[[], SecretStore]
    tf: TfInputs
    owners: list[str]
    audit: Audit
    read_only: str = ""
    _names: dict[str, str] = field(default_factory=dict, init=False)

    # --- helpers -----------------------------------------------------------------------

    def _write(self, kind: str, target: str, action: str, detail: str, work: Callable[[], Any]) -> Any:
        if self.read_only:
            raise PermissionError(f"{self.read_only}: live Entra edits are disabled here")
        try:
            result = work()
        except Exception as error:
            self.audit(kind, target, action, f"{detail}: {error}"[:500], "failure")
            raise
        self.audit(kind, target, action, detail, "success")
        return result

    @property
    def _base_names(self) -> set[str]:
        names = self.tf.entra_names
        return {names.platform_api, names.mcp_gateway_api, names.vdi_client}

    def _app(self, object_id: str) -> Obj:
        """Only apps this portal manages (tagged); other tenant apps are not reachable from here."""
        app = self.graph.get_app(object_id)
        if app is None or MANAGED_TAG not in (app.get("tags") or []):
            raise LookupError(f"no managed application {object_id}")
        return app

    def _sp(self, app: Obj) -> Obj:
        sp = self.graph.find_sp(app["appId"])
        if sp is None:
            sp = self.graph.upsert_sp(app["appId"], {"tags": [MANAGED_TAG]})
        return sp

    def _resource(self, api: str) -> Obj:
        """The resource application for a permission, from its key."""
        if api == "graph":
            return {
                "appId": GRAPH_APP_ID,
                "displayName": "Microsoft Graph",
                "api": {
                    "oauth2PermissionScopes": [
                        {"id": i, "value": v, "isEnabled": True} for v, i in GRAPH_SCOPES.items()
                    ]
                },
                "appRoles": [],
            }
        name = self.tf.entra_names.platform_api if api == "platform" else self.tf.entra_names.mcp_gateway_api
        app = self.graph.find_app(name)
        if app is None:
            raise LookupError(f"the {api} API app does not exist")
        return app

    def _name_of(self, object_id: str) -> str:
        if object_id not in self._names:
            found = self.graph.directory_object(object_id) or {}
            self._names[object_id] = str(found.get("userPrincipalName") or found.get("displayName") or object_id)
        return self._names[object_id]

    # --- reading -----------------------------------------------------------------------

    def apps(self) -> list[dict[str, Any]]:
        apps = self.graph.managed_apps(MANAGED_TAG)
        return sorted(
            (
                {
                    "id": a["id"],
                    "appId": a["appId"],
                    "displayName": a["displayName"],
                    "kind": "platform" if a["displayName"] in self._base_names else "app",
                }
                for a in apps
            ),
            key=lambda a: (a["kind"] != "platform", a["displayName"]),
        )

    def permission_options(self) -> dict[str, dict[str, list[str]]]:
        """What an app may ask for: enabled scopes and app-assignable roles of each known API."""
        options: dict[str, dict[str, list[str]]] = {}
        for api in ("platform", "gateway", "graph"):
            try:
                resource = self._resource(api)
            except LookupError:
                continue
            scopes = (resource.get("api") or {}).get("oauth2PermissionScopes") or []
            roles = resource.get("appRoles") or []
            options[api] = {
                "Scope": sorted(s["value"] for s in scopes if s.get("isEnabled", True)),
                "Role": sorted(
                    r["value"]
                    for r in roles
                    if r.get("isEnabled", True) and "Application" in (r.get("allowedMemberTypes") or [])
                ),
            }
        return options

    def _permissions(self, app: Obj) -> list[dict[str, str]]:
        known = {GRAPH_APP_ID: self._resource("graph")}
        for api in ("platform", "gateway"):
            try:
                resource = self._resource(api)
                known[resource["appId"]] = {**resource, "key": api}
            except LookupError:
                continue
        result = []
        for entry in app.get("requiredResourceAccess") or []:
            resource = known.get(entry["resourceAppId"], {})
            scopes = {s["id"]: s["value"] for s in (resource.get("api") or {}).get("oauth2PermissionScopes") or []}
            roles = {r["id"]: r["value"] for r in resource.get("appRoles") or []}
            for access in entry["resourceAccess"]:
                lookup = scopes if access["type"] == "Scope" else roles
                result.append(
                    {
                        "api": resource.get(
                            "key", "graph" if entry["resourceAppId"] == GRAPH_APP_ID else entry["resourceAppId"]
                        ),
                        "type": access["type"],
                        "value": lookup.get(access["id"], access["id"]),
                    }
                )
        return result

    def app(self, object_id: str) -> dict[str, Any]:
        app = self._app(object_id)
        sp = self.graph.find_sp(app["appId"])
        roles = {r["id"]: r["value"] for r in app.get("appRoles") or []}
        assignments = [
            {
                "id": a["id"],
                "principal_id": a["principalId"],
                "principal": self._name_of(a["principalId"]),
                "role": roles.get(a["appRoleId"], "(default)" if a["appRoleId"] == DEFAULT_ROLE else a["appRoleId"]),
            }
            for a in (self.graph.assignments(sp["id"]) if sp else [])
        ]
        consent = [
            {"id": g["id"], "resource": self._name_of(g["resourceId"]), "scope": g["scope"].strip()}
            for g in (self.graph.grants(sp["id"]) if sp else [])
        ]
        return {
            "id": app["id"],
            "appId": app["appId"],
            "displayName": app["displayName"],
            "kind": "platform" if app["displayName"] in self._base_names else "app",
            "notes": app.get("notes") or "",
            "identifierUris": app.get("identifierUris") or [],
            "redirects": {
                "web": (app.get("web") or {}).get("redirectUris") or [],
                "spa": (app.get("spa") or {}).get("redirectUris") or [],
                "public": (app.get("publicClient") or {}).get("redirectUris") or [],
            },
            "permissions": self._permissions(app),
            "scopes": (app.get("api") or {}).get("oauth2PermissionScopes") or [],
            "appRoles": app.get("appRoles") or [],
            "secrets": [
                {k: c.get(k) for k in ("keyId", "displayName", "endDateTime", "hint")}
                for c in app.get("passwordCredentials") or []
            ],
            "owners": self.graph.owner_details("applications", app["id"]),
            "enterprise": {
                "id": sp["id"] if sp else None,
                "assignmentRequired": bool((sp or {}).get("appRoleAssignmentRequired")),
            },
            "assignments": assignments,
            "consent": consent,
        }

    # --- app registrations -----------------------------------------------------------------

    def create_app(self, spec: CreateApp) -> Obj:
        body = {
            "displayName": spec.name,
            "uniqueName": spec.name,
            "signInAudience": "AzureADMyOrg",
            "tags": [MANAGED_TAG],
            "notes": f"Registered in the AI platform portal. {spec.description}".strip(),
        }

        def work() -> Obj:
            app = self.graph.create_app(body)
            sp = self.graph.upsert_sp(app["appId"], {"tags": [MANAGED_TAG]})
            for owner in self.owners:
                self.graph.add_owner("applications", app["id"], owner)
                self.graph.add_owner("servicePrincipals", sp["id"], owner)
            return app

        created: Obj = self._write("app", spec.name, "create", "app registration and enterprise app", work)
        return {"id": created["id"], "appId": created["appId"], "displayName": spec.name}

    def delete_app(self, object_id: str) -> None:
        app = self._app(object_id)
        if app["displayName"] in self._base_names:
            raise ValueError(f"{app['displayName']} is a platform app and cannot be deleted here")
        self._write(
            "app", app["displayName"], "delete", "restorable for 30 days", lambda: self.graph.delete_app(object_id)
        )

    def set_redirects(self, object_id: str, redirects: Redirects) -> None:
        app = self._app(object_id)
        body = {
            "web": {"redirectUris": redirects.web},
            "spa": {"redirectUris": redirects.spa},
            "publicClient": {"redirectUris": redirects.public},
            "isFallbackPublicClient": bool(redirects.public),
        }
        detail = f"{len(redirects.web)} web, {len(redirects.spa)} SPA, {len(redirects.public)} public"
        self._write(
            "app",
            app["displayName"],
            "update",
            f"redirect URIs: {detail}",
            lambda: self.graph.update_app(object_id, body),
        )

    def set_permissions(self, object_id: str, permissions: list[Permission]) -> None:
        app = self._app(object_id)
        by_resource: dict[str, list[Obj]] = {}
        for permission in permissions:
            resource = self._resource(permission.api)
            pool = (
                (resource.get("api") or {}).get("oauth2PermissionScopes")
                if permission.type == "Scope"
                else resource.get("appRoles")
            )
            match = next((p for p in pool or [] if p["value"] == permission.value and p.get("isEnabled", True)), None)
            if match is None:
                kind = "scope" if permission.type == "Scope" else "role"
                raise ValueError(f"{resource['displayName']} has no {kind} {permission.value}")
            by_resource.setdefault(resource["appId"], []).append({"id": match["id"], "type": permission.type})
        body = {"requiredResourceAccess": [{"resourceAppId": k, "resourceAccess": v} for k, v in by_resource.items()]}
        values = ", ".join(f"{p.api}:{p.value}" for p in permissions) or "none"
        self._write(
            "app",
            app["displayName"],
            "update",
            f"API permissions: {values}",
            lambda: self.graph.update_app(object_id, body),
        )

    def expose_api(self, object_id: str, spec: ExposeApi) -> None:
        app = self._app(object_id)
        live_api = app.get("api") or {}
        live = {s["value"]: s for s in live_api.get("oauth2PermissionScopes") or []}
        wanted = [
            {
                "id": live[s.value]["id"] if s.value in live else _id(spec.identifier_uri, "scope", s.value),
                "value": s.value,
                "type": "Admin" if s.admin_only else "User",
                "adminConsentDisplayName": s.name,
                "adminConsentDescription": s.description or s.name,
                "userConsentDisplayName": s.name,
                "userConsentDescription": s.description or s.name,
                "isEnabled": True,
            }
            for s in spec.scopes
        ]
        leaving = [{**s, "isEnabled": False} for v, s in live.items() if v not in {w["value"] for w in wanted}]
        api = {**live_api, "requestedAccessTokenVersion": 2}

        def work() -> None:
            if leaving:  # Entra removes a scope only once it is disabled
                self.graph.update_app(object_id, {"api": {**api, "oauth2PermissionScopes": [*wanted, *leaving]}})
            self.graph.update_app(
                object_id, {"identifierUris": [spec.identifier_uri], "api": {**api, "oauth2PermissionScopes": wanted}}
            )

        detail = f"{spec.identifier_uri}; scopes {', '.join(s.value for s in spec.scopes) or 'none'}"
        self._write("app", app["displayName"], "update", f"exposed API: {detail}", work)

    def set_app_roles(self, object_id: str, roles: list[AppRoleSpec]) -> None:
        app = self._app(object_id)
        uri = (app.get("identifierUris") or [f"api://{app['appId']}"])[0]
        live = {r["value"]: r for r in app.get("appRoles") or []}
        members = {"Application": ["Application"], "User": ["User"], "Both": ["User", "Application"]}
        wanted = [
            {
                "id": live[r.value]["id"] if r.value in live else _id(uri, "role", r.value),
                "value": r.value,
                "displayName": r.name,
                "description": r.description or r.name,
                "allowedMemberTypes": members[r.members],
                "isEnabled": r.enabled,
            }
            for r in roles
        ]
        leaving = [{**r, "isEnabled": False} for v, r in live.items() if v not in {w["value"] for w in wanted}]

        def work() -> None:
            if leaving:  # Entra removes a role only once it is disabled
                self.graph.update_app(object_id, {"appRoles": [*wanted, *leaving]})
            self.graph.update_app(object_id, {"appRoles": wanted})

        detail = f"app roles: {', '.join(r.value for r in roles) or 'none'}"
        self._write("app_role", app["displayName"], "update", detail, work)

    def add_owner(self, object_id: str, user: str) -> None:
        app = self._app(object_id)
        person = self.graph.resolve_user(user)
        if person is None:
            raise LookupError(f"no user {user} in this tenant")
        sp = self._sp(app)

        def work() -> None:
            self.graph.add_owner("applications", object_id, person["id"])
            self.graph.add_owner("servicePrincipals", sp["id"], person["id"])

        self._write("owner", app["displayName"], "create", f"owner {user}", work)

    def remove_owner(self, object_id: str, owner_id: str) -> None:
        """Removed from the registration and its enterprise app, so no ownership is left behind."""
        app = self._app(object_id)
        sp = self._sp(app)
        app_owners = {o["id"] for o in self.graph.owner_details("applications", object_id)}
        sp_owners = {o["id"] for o in self.graph.owner_details("servicePrincipals", sp["id"])}
        if len(app_owners - {owner_id}) < 1 or len(sp_owners - {owner_id}) < 1:
            raise ValueError("an app keeps at least one owner")

        def work() -> None:
            if owner_id in app_owners:
                self.graph.remove_owner("applications", object_id, owner_id)
            if owner_id in sp_owners:
                self.graph.remove_owner("servicePrincipals", sp["id"], owner_id)

        self._write("owner", app["displayName"], "delete", f"owner {owner_id}", work)

    # --- secrets ------------------------------------------------------------------------------

    def create_secret(self, object_id: str, request: SecretRequest) -> dict[str, Any]:
        """A client secret, written straight to Key Vault; its value is never returned."""
        app = self._app(object_id)
        name = request.vault_secret or f"{app['displayName']}-client-secret"
        end = (datetime.now(UTC) + timedelta(days=request.days)).isoformat(timespec="seconds").replace("+00:00", "Z")

        def work() -> dict[str, Any]:
            created = self.graph.add_password(object_id, request.display_name, end)
            key_id = created["keyId"]
            try:
                self.vault().set_secret(name, created["secretText"], {"app": app["displayName"], "keyId": key_id})
            except Exception as error:
                self.graph.remove_password(object_id, key_id)  # never leave a secret nobody can read
                raise RuntimeError(f"Key Vault refused the secret, so it was revoked again: {error}") from error
            finally:
                created.pop("secretText", None)
            return {"key_id": key_id, "display_name": request.display_name, "end": end, "vault_secret": name}

        result: dict[str, Any] = self._write(
            "app", app["displayName"], "create", f"client secret to Key Vault {name}", work
        )
        return result

    def remove_secret(self, object_id: str, key_id: str) -> None:
        app = self._app(object_id)
        self._write(
            "app",
            app["displayName"],
            "delete",
            f"client secret {key_id}",
            lambda: self.graph.remove_password(object_id, key_id),
        )

    # --- enterprise app ------------------------------------------------------------------------

    def set_assignment_required(self, object_id: str, required: bool) -> None:
        app = self._app(object_id)
        self._write(
            "service_principal",
            app["displayName"],
            "update",
            f"assignment required: {required}",
            lambda: self.graph.upsert_sp(app["appId"], {"appRoleAssignmentRequired": required}),
        )

    def assign(self, object_id: str, spec: AssignmentSpec) -> Obj:
        app = self._app(object_id)
        sp = self._sp(app)
        role_id = DEFAULT_ROLE
        if spec.role:
            role = next((r for r in app.get("appRoles") or [] if r["value"] == spec.role and r.get("isEnabled")), None)
            if role is None:
                raise ValueError(f"{app['displayName']} has no enabled role {spec.role}")
            role_id = role["id"]
        detail = f"{self._name_of(spec.principal_id)} -> {spec.role or 'default role'}"
        result: Obj = self._write(
            "app_role_assignment",
            app["displayName"],
            "create",
            detail,
            lambda: self.graph.assign(sp["id"], spec.principal_id, role_id),
        )
        return result

    def unassign(self, object_id: str, assignment_id: str) -> None:
        app = self._app(object_id)
        sp = self._sp(app)
        self._write(
            "app_role_assignment",
            app["displayName"],
            "delete",
            f"assignment {assignment_id}",
            lambda: self.graph.unassign(sp["id"], assignment_id),
        )

    def grant_consent(self, object_id: str) -> dict[str, list[str]]:
        """Admin consent (all users) for the app's delegated permissions."""
        app = self._app(object_id)
        client = self._sp(app)
        granted: list[str] = []
        skipped: list[str] = []

        def work() -> None:
            existing = {g["resourceId"]: g for g in self.graph.grants(client["id"])}
            for entry in app.get("requiredResourceAccess") or []:
                scopes_by_id = self._scope_values(entry["resourceAppId"])
                values = sorted(
                    scopes_by_id[a["id"]]
                    for a in entry["resourceAccess"]
                    if a["type"] == "Scope" and a["id"] in scopes_by_id
                )
                if not values:
                    continue
                resource_sp = self.graph.find_sp(entry["resourceAppId"])
                if resource_sp is None:
                    skipped.append(f"{entry['resourceAppId']} (no enterprise app in this tenant)")
                    continue
                scope = " ".join(values)
                current = existing.get(resource_sp["id"])
                if current is None:
                    self.graph.create_grant(client["id"], resource_sp["id"], scope)
                elif sorted(current["scope"].split()) != values:
                    self.graph.update_grant(current["id"], scope)
                granted.append(f"{self._name_of(resource_sp['id'])}: {scope}")

        self._write("delegated_grant", app["displayName"], "create", "admin consent", work)
        return {"granted": granted, "skipped": skipped}

    def _scope_values(self, resource_app_id: str) -> dict[str, str]:
        if resource_app_id == GRAPH_APP_ID:
            return {i: v for v, i in GRAPH_SCOPES.items()}
        resource = self.graph.find_app_by_client_id(resource_app_id) or {}
        return {s["id"]: s["value"] for s in (resource.get("api") or {}).get("oauth2PermissionScopes") or []}

    def revoke_consent(self, object_id: str) -> None:
        app = self._app(object_id)
        client = self._sp(app)

        def work() -> None:
            for grant in self.graph.grants(client["id"]):
                self.graph.delete_grant(grant["id"])

        self._write("delegated_grant", app["displayName"], "delete", "admin consent revoked", work)

    # --- groups ------------------------------------------------------------------------------

    @property
    def _prefix(self) -> str:
        return f"{self.tf.entra_names.res_group_prefix}-"

    def _group(self, group_id: str) -> Obj:
        group = next((g for g in self.graph.groups_with_prefix(self._prefix) if g["id"] == group_id), None)
        if group is None:
            raise LookupError(f"no access group {group_id}")
        return group

    def groups(self) -> list[dict[str, Any]]:
        return sorted(
            (
                {
                    "id": g["id"],
                    "displayName": g["displayName"],
                    "key": g["displayName"].removeprefix(self._prefix),
                    "description": g.get("description") or "",
                    "members": len(self.graph.members(g["id"])),
                }
                for g in self.graph.groups_with_prefix(self._prefix)
            ),
            key=lambda g: g["key"],
        )

    def group(self, group_id: str) -> dict[str, Any]:
        group = self._group(group_id)
        return {
            **group,
            "key": group["displayName"].removeprefix(self._prefix),
            "members": self.graph.members(group_id),
        }

    def create_group(self, spec: GroupSpec) -> Obj:
        name = f"{self._prefix}{spec.key}"
        if any(g["displayName"] == name for g in self.graph.groups_with_prefix(self._prefix)):
            raise ValueError(f"{name} exists already")
        body = {
            "displayName": name,
            "description": spec.description,
            "securityEnabled": True,
            "mailEnabled": False,
            "mailNickname": name.lower(),
            "owners@odata.bind": [f"https://graph.microsoft.com/v1.0/directoryObjects/{o}" for o in self.owners],
        }
        created: Obj = self._write("group", name, "create", "security group", lambda: self.graph.create_group(body))
        return created

    def update_group(self, group_id: str, description: str) -> None:
        group = self._group(group_id)
        self._write(
            "group",
            group["displayName"],
            "update",
            "description",
            lambda: self.graph.update_group(group_id, {"description": description[:900]}),
        )

    def delete_group(self, group_id: str) -> None:
        group = self._group(group_id)
        self._write(
            "group", group["displayName"], "delete", "restorable for 30 days", lambda: self.graph.delete_group(group_id)
        )

    def add_member(self, group_id: str, user: str) -> None:
        group = self._group(group_id)
        person = self.graph.resolve_user(user)
        if person is None:
            raise LookupError(f"no user {user} in this tenant (invite guests first)")
        self._write(
            "group_member",
            f"{group['displayName']} + {user}",
            "create",
            "add member",
            lambda: self.graph.add_member(group_id, person["id"]),
        )

    def remove_member(self, group_id: str, user_id: str) -> None:
        group = self._group(group_id)
        self._write(
            "group_member",
            f"{group['displayName']} - {self._name_of(user_id)}",
            "delete",
            "remove member",
            lambda: self.graph.remove_member(group_id, user_id),
        )
