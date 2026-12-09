"""ports.Directory over Microsoft Graph v1.0, as the signed-in operator (delegated rights)."""

from typing import Any
from urllib.parse import quote

from admin_ui.http import Rest, RestError, azure_cli_token
from admin_ui.ports import Obj

GRAPH = "https://graph.microsoft.com/v1.0"
UPSERT = {"Prefer": "create-if-missing"}
ADVANCED = {"ConsistencyLevel": "eventual"}
ALREADY_EXISTS = "added object references already exist"


def _q(value: str) -> str:
    """A value inside an OData string literal ('' escapes ')."""
    return value.replace("'", "''")


def _ref(object_id: str) -> Obj:
    return {"@odata.id": f"{GRAPH}/directoryObjects/{object_id}"}


class GraphDirectory:
    def __init__(self, rest: Rest | None = None) -> None:
        self.rest = rest or Rest(GRAPH, azure_cli_token("https://graph.microsoft.com/.default"))

    # applications
    def find_app(self, unique_name: str) -> Obj | None:
        found: Obj | None = self.rest.get_or_none(f"/applications(uniqueName='{quote(_q(unique_name))}')")
        return found

    def find_app_by_client_id(self, client_id: str) -> Obj | None:
        found: Obj | None = self.rest.get_or_none(f"/applications(appId='{quote(_q(client_id))}')")
        return found

    def upsert_app(self, unique_name: str, body: Obj) -> Obj:
        path = f"/applications(uniqueName='{quote(_q(unique_name))}')"
        created: Obj | None = self.rest.call("PATCH", path, body, headers=UPSERT)
        if created:
            return created
        current: Obj = self.rest.call("GET", path)
        return current

    def update_app(self, object_id: str, body: Obj) -> None:
        self.rest.call("PATCH", f"/applications/{object_id}", body)

    def delete_app(self, object_id: str) -> None:
        self.rest.call("DELETE", f"/applications/{object_id}")

    def managed_apps(self, tag: str) -> list[Obj]:
        params = {"$filter": f"tags/any(t:t eq '{_q(tag)}')", "$count": "true", "$select": "id,appId,displayName,tags"}
        return self.rest.get_all("/applications", params=params, headers=ADVANCED)

    # service principals
    def find_sp(self, app_id: str) -> Obj | None:
        found: Obj | None = self.rest.get_or_none(f"/servicePrincipals(appId='{quote(_q(app_id))}')")
        return found

    def upsert_sp(self, app_id: str, body: Obj) -> Obj:
        path = f"/servicePrincipals(appId='{quote(_q(app_id))}')"
        created: Obj | None = self.rest.call("PATCH", path, body, headers=UPSERT)
        if created:
            return created
        current: Obj = self.rest.call("GET", path)
        return current

    def owners(self, collection: str, object_id: str) -> set[str]:
        return {o["id"] for o in self.rest.get_all(f"/{collection}/{object_id}/owners", params={"$select": "id"})}

    def add_owner(self, collection: str, object_id: str, owner_id: str) -> None:
        self._add_ref(f"/{collection}/{object_id}/owners/$ref", owner_id)

    def _add_ref(self, path: str, object_id: str) -> None:
        try:
            self.rest.call("POST", path, _ref(object_id))
        except RestError as error:
            if error.status != 400 or ALREADY_EXISTS not in error.body:
                raise

    # groups
    def groups_with_prefix(self, prefix: str) -> list[Obj]:
        params = {"$filter": f"startswith(displayName,'{_q(prefix)}')", "$select": "id,displayName,description"}
        return self.rest.get_all("/groups", params=params)

    def create_group(self, body: Obj) -> Obj:
        created: Obj = self.rest.call("POST", "/groups", body)
        return created

    def update_group(self, object_id: str, body: Obj) -> None:
        self.rest.call("PATCH", f"/groups/{object_id}", body)

    def delete_group(self, object_id: str) -> None:
        self.rest.call("DELETE", f"/groups/{object_id}")

    def members(self, group_id: str) -> list[Obj]:
        params = {"$select": "id,userPrincipalName"}
        return self.rest.get_all(f"/groups/{group_id}/members/microsoft.graph.user", params=params)

    def add_member(self, group_id: str, user_id: str) -> None:
        self._add_ref(f"/groups/{group_id}/members/$ref", user_id)

    def remove_member(self, group_id: str, user_id: str) -> None:
        self.rest.call("DELETE", f"/groups/{group_id}/members/{user_id}/$ref")

    def resolve_user(self, upn_or_id: str) -> Obj | None:
        found: Obj | None = self.rest.get_or_none(
            f"/users/{quote(upn_or_id, safe='@')}", params={"$select": "id,userPrincipalName"}
        )
        return found

    # app role assignments
    def assignments(self, resource_sp_id: str) -> list[Obj]:
        return self.rest.get_all(f"/servicePrincipals/{resource_sp_id}/appRoleAssignedTo")

    def assign(self, resource_sp_id: str, principal_id: str, app_role_id: str) -> Obj:
        body = {"principalId": principal_id, "resourceId": resource_sp_id, "appRoleId": app_role_id}
        created: Obj = self.rest.call("POST", f"/servicePrincipals/{resource_sp_id}/appRoleAssignedTo", body)
        return created

    def unassign(self, resource_sp_id: str, assignment_id: str) -> None:
        self.rest.call("DELETE", f"/servicePrincipals/{resource_sp_id}/appRoleAssignedTo/{assignment_id}")

    # delegated permission grants (tenant-wide admin consent only)
    def grants(self, client_sp_id: str) -> list[Obj]:
        params = {"$filter": f"clientId eq '{_q(client_sp_id)}'"}
        items = self.rest.get_all("/oauth2PermissionGrants", params=params)
        return [g for g in items if g.get("consentType") == "AllPrincipals"]

    def create_grant(self, client_sp_id: str, resource_sp_id: str, scope: str) -> Obj:
        body = {"clientId": client_sp_id, "consentType": "AllPrincipals", "resourceId": resource_sp_id, "scope": scope}
        created: Obj = self.rest.call("POST", "/oauth2PermissionGrants", body)
        return created

    def update_grant(self, grant_id: str, scope: str) -> None:
        self.rest.call("PATCH", f"/oauth2PermissionGrants/{grant_id}", {"scope": scope})

    def delete_grant(self, grant_id: str) -> None:
        self.rest.call("DELETE", f"/oauth2PermissionGrants/{grant_id}")

    # federated identity credentials
    def credentials(self, app_object_id: str) -> list[Obj]:
        return self.rest.get_all(f"/applications/{app_object_id}/federatedIdentityCredentials")

    def put_credential(self, app_object_id: str, body: Obj, existing_id: str | None) -> Obj:
        path = f"/applications/{app_object_id}/federatedIdentityCredentials"
        if existing_id is None:
            created: Obj = self.rest.call("POST", path, body)
            return created
        changes: dict[str, Any] = {k: v for k, v in body.items() if k != "name"}
        self.rest.call("PATCH", f"{path}/{existing_id}", changes)
        return {**body, "id": existing_id}

    def me(self) -> Obj:
        """The signed-in operator."""
        found: Obj = self.rest.call("GET", "/me", params={"$select": "id,userPrincipalName"})
        return found

    # --- for the live Entra pages -------------------------------------------------------

    def get_app(self, object_id: str) -> Obj | None:
        found: Obj | None = self.rest.get_or_none(f"/applications/{object_id}")
        return found

    def create_app(self, body: Obj) -> Obj:
        created: Obj = self.rest.call("POST", "/applications", body)
        return created

    def owner_details(self, collection: str, object_id: str) -> list[Obj]:
        params = {"$select": "id,displayName,userPrincipalName"}
        return self.rest.get_all(f"/{collection}/{object_id}/owners", params=params)

    def remove_owner(self, collection: str, object_id: str, owner_id: str) -> None:
        self.rest.call("DELETE", f"/{collection}/{object_id}/owners/{owner_id}/$ref")

    def add_password(self, object_id: str, display_name: str, end: str) -> Obj:
        body = {"passwordCredential": {"displayName": display_name, "endDateTime": end}}
        created: Obj = self.rest.call("POST", f"/applications/{object_id}/addPassword", body)
        return created

    def remove_password(self, object_id: str, key_id: str) -> None:
        self.rest.call("POST", f"/applications/{object_id}/removePassword", {"keyId": key_id})

    def directory_object(self, object_id: str) -> Obj | None:
        found: Obj | None = self.rest.get_or_none(
            f"/directoryObjects/{object_id}", params={"$select": "id,displayName,userPrincipalName"}
        )
        return found
