"""ports.Apim over Azure Resource Manager, for the one APIM service Terraform procured."""

from admin_ui.http import Rest, RestError, azure_cli_token
from admin_ui.ports import Obj

ARM = "https://management.azure.com"
API_VERSION = "2024-05-01"
VERSION = {"api-version": API_VERSION}
RAW = {"api-version": API_VERSION, "format": "rawxml"}


class ArmApim:
    def __init__(self, service_id: str, rest: Rest | None = None) -> None:
        if not service_id.startswith("/subscriptions/") or "/Microsoft.ApiManagement/service/" not in service_id:
            raise ValueError("service_id must be an APIM resource ID")
        self.rest = rest or Rest(ARM, azure_cli_token("https://management.azure.com/.default"))
        self.base = service_id

    def _url(self, path: str) -> str:
        return f"{self.base}/{path}"

    def get(self, path: str) -> Obj | None:
        found: Obj | None = self.rest.get_or_none(self._url(path), params=VERSION)
        return found

    def list(self, collection: str) -> list[Obj]:
        """Items of a collection; empty when its parent (for example a planned API) does not exist yet."""
        try:
            return self.rest.get_all(self._url(collection), params=VERSION)
        except RestError as error:
            if error.status == 404:
                return []
            raise

    def put(self, path: str, properties: Obj) -> Obj:
        response = self.rest.request("PUT", self._url(path), {"properties": properties}, params=VERSION)
        if response.status_code == 202:
            self.rest.wait(response)
            return self.rest.call("GET", self._url(path), params=VERSION) or {}
        if response.status_code >= 400:
            raise RestError("PUT", str(response.url), response.status_code, response.text)
        return response.json() if response.content else {}

    def delete(self, path: str) -> None:
        response = self.rest.request("DELETE", self._url(path), headers={"If-Match": "*"}, params=VERSION)
        if response.status_code == 202:
            self.rest.wait(response)
        elif response.status_code not in (200, 204, 404):
            raise RestError("DELETE", str(response.url), response.status_code, response.text)

    def get_policy(self, path: str) -> str | None:
        """API policies come back as the raw XML itself, fragments as JSON with properties.value."""
        response = self.rest.request("GET", self._url(path), params=RAW)
        if response.status_code == 404:
            return None
        if response.status_code >= 400:
            raise RestError("GET", str(response.url), response.status_code, response.text)
        if "json" in response.headers.get("content-type", ""):
            return str((response.json().get("properties") or {}).get("value", ""))
        return response.text

    def put_policy(self, path: str, xml: str) -> None:
        properties: Obj = {"format": "rawxml", "value": xml}
        if path.startswith("policyFragments/"):
            properties = {**properties, "description": "Edge event (logging plan L4); managed by the admin UI."}
        response = self.rest.request("PUT", self._url(path), {"properties": properties}, params=VERSION)
        if response.status_code == 202:
            self.rest.wait(response)
        elif response.status_code >= 400:
            raise RestError("PUT", str(response.url), response.status_code, response.text)
