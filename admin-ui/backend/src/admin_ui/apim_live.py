"""Live APIM management for the portal: APIs, operations, policies (structured or guarded
XML), policy fragments, backends and named values, written straight to APIM.

Live APIM is the source of truth; the reconciler no longer manages APIM. Every
write is validated here, policy XML passes policy_guard, and every attempt is
audited (success or failure).
"""

import re
from collections.abc import Callable
from dataclasses import dataclass
from typing import Any, Literal, Self

from pydantic import BaseModel, ConfigDict, Field, model_validator

from admin_ui.config import NAME_PATTERN, origin_only
from admin_ui.policy_forms import CustomPolicy, FormContext, PolicyForm, parse_policy, render_form
from admin_ui.policy_guard import PolicyRejected, check_policy
from admin_ui.ports import Apim, Obj

Audit = Callable[[str, str, str, str, str], None]  # kind, target, action, detail, result
PATH = re.compile(r"^[a-z0-9][a-z0-9/_.-]{0,99}$")
URL_TEMPLATE = re.compile(r"^/[A-Za-z0-9/{}._*~-]{0,200}$")
TEMPLATE_PARAM = re.compile(r"\{([A-Za-z0-9_-]{1,64})\}")


SAFE_DEFAULT = PolicyForm(template="custom", custom=CustomPolicy(auth="entra", kill_switch=True))


class Body(BaseModel):
    model_config = ConfigDict(extra="forbid", frozen=True)


class ApiBody(Body):
    displayName: str = Field(min_length=1, max_length=200)
    path: str = Field(pattern=PATH.pattern)
    protocols: list[Literal["https", "http"]] = ["https"]
    subscriptionRequired: bool = False
    description: str = Field(default="", max_length=1000)

    @model_validator(mode="after")
    def _no_climbing(self) -> Self:
        if ".." in self.path:
            raise ValueError("an API path may not contain '..'")
        return self


class OperationBody(Body):
    displayName: str = Field(min_length=1, max_length=200)
    method: Literal["GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS"]
    urlTemplate: str = Field(pattern=URL_TEMPLATE.pattern)
    description: str = Field(default="", max_length=1000)


class BackendBody(Body):
    url: str = Field(min_length=8, max_length=300)
    description: str = Field(default="", max_length=1000)


class NamedValueBody(Body):
    value: str = Field(max_length=4096)


class PolicyBody(Body):
    """Exactly one of: a structured form, or hand-written XML (Advanced)."""

    form: PolicyForm | None = None
    xml: str | None = Field(default=None, max_length=64 * 1024)

    @model_validator(mode="after")
    def _one(self) -> Self:
        if (self.form is None) == (self.xml is None):
            raise ValueError("send either a form or XML")
        return self


class PolicyScope(Body):
    """No API: the global policy. API only: that API. API and operation: that operation."""

    api: str | None = Field(default=None, pattern=NAME_PATTERN)
    operation: str | None = Field(default=None, pattern=NAME_PATTERN)

    @property
    def path(self) -> str:
        if self.api is None:
            return "policies/policy"
        if self.operation is None:
            return f"apis/{self.api}/policies/policy"
        return f"apis/{self.api}/operations/{self.operation}/policies/policy"


def _named(name: str) -> str:
    if not re.fullmatch(NAME_PATTERN, name):
        raise ValueError(f"{name!r}: 1-64 letters, digits, dot, dash or underscore")
    return name


@dataclass
class ApimLive:
    apim: Apim
    context: Callable[[], FormContext]
    approved: Callable[[], list[str]]
    audit: Audit
    # Set where Apply needs two-step approval: live edits would sidestep it, so they are refused.
    read_only: str = ""
    # Access groups (RES) as {id, name}: policy forms pick groups by name, store object IDs.
    groups: Callable[[], list[dict[str, str]]] = lambda: []

    # --- reading -------------------------------------------------------------------

    def overview(self) -> dict[str, Any]:
        named = [
            {
                "name": n["name"],
                "displayName": (n.get("properties") or {}).get("displayName", n["name"]),
                "secret": bool((n.get("properties") or {}).get("secret")),
                "value": None
                if (n.get("properties") or {}).get("secret")
                else (n.get("properties") or {}).get("value"),
            }
            for n in self.apim.list("namedValues")
        ]
        return {
            "apis": [
                {"name": a["name"], **_pick(a, "displayName", "path", "protocols")} for a in self.apim.list("apis")
            ],
            "backends": [{"name": b["name"], **_pick(b, "url", "description")} for b in self.apim.list("backends")],
            "named_values": named,
            "fragments": [f["name"] for f in self.apim.list("policyFragments")],
            "approved_backends": self.approved(),
            "groups": self.groups(),
            "read_only": self.read_only,
        }

    def api_detail(self, name: str) -> dict[str, Any]:
        api = self.apim.get(f"apis/{_named(name)}")
        if api is None:
            raise LookupError(f"no API {name}")
        operations = self.apim.list(f"apis/{name}/operations")
        return {
            "api": {"name": name, **(api.get("properties") or {})},
            "operations": [{"name": o["name"], "properties": o.get("properties") or {}} for o in operations],
            "policy": self.get_policy(PolicyScope(api=name)),
        }

    def get_policy(self, scope: PolicyScope) -> dict[str, Any]:
        xml = self.apim.get_policy(scope.path)
        mode, form = parse_policy(xml, scope.api or "")
        return {"scope": scope.path, "mode": mode, "form": form.model_dump(mode="json") if form else None, "xml": xml}

    def get_fragment(self, name: str) -> str | None:
        return self.apim.get_policy(f"policyFragments/{_named(name)}")

    # --- writing -------------------------------------------------------------------

    def _write(self, kind: str, target: str, action: str, detail: str, work: Callable[[], object]) -> None:
        if self.read_only:
            raise PermissionError(f"{self.read_only}: live APIM edits are disabled here")
        try:
            work()
        except Exception as error:
            self.audit(kind, target, action, f"{detail}: {error}"[:500], "failure")
            raise
        self.audit(kind, target, action, detail, "success")

    def put_api(self, name: str, body: ApiBody) -> None:
        """A new API starts closed: Entra token required, kill switch on, before any operation exists."""
        path = f"apis/{_named(name)}"
        new = self.apim.get(path) is None
        props = {**body.model_dump(), "apiRevision": "1"}
        self._write("apim_route", path, "update", f"path {body.path}", lambda: self.apim.put(path, props))
        if new:
            self.put_policy(PolicyScope(api=name), PolicyBody(form=SAFE_DEFAULT))

    def delete_api(self, name: str) -> None:
        path = f"apis/{_named(name)}"
        self._write(
            "apim_route", path, "delete", "API with its operations and policies", lambda: self.apim.delete(path)
        )

    def put_operation(self, api: str, name: str, body: OperationBody) -> None:
        path = f"apis/{_named(api)}/operations/{_named(name)}"
        if self.apim.get_policy(f"apis/{api}/policies/policy") is None:
            raise ValueError(f"API {api} has no policy: give it a policy first, so no route is ever open")
        params = [{"name": p, "type": "string", "required": True} for p in TEMPLATE_PARAM.findall(body.urlTemplate)]
        props = {**body.model_dump(), "templateParameters": params}
        detail = f"{body.method} {body.urlTemplate}"
        self._write("apim_operation", path, "update", detail, lambda: self.apim.put(path, props))

    def delete_operation(self, api: str, name: str) -> None:
        path = f"apis/{_named(api)}/operations/{_named(name)}"
        self._write("apim_operation", path, "delete", "operation", lambda: self.apim.delete(path))

    def _xml_for(self, scope: PolicyScope, body: PolicyBody) -> str:
        if body.form is not None:
            if body.form.template in ("mcp", "llm") and (scope.api is None or scope.operation is not None):
                raise ValueError(f"the {body.form.template} template applies to an API, not to {scope.path}")
            return render_form(body.form, scope.api or "", self.context())
        assert body.xml is not None
        return body.xml

    def _guard(self, xml: str, root: str) -> None:
        fragments = {f["name"] for f in self.apim.list("policyFragments")}
        check_policy(xml, root=root, approved=self.approved(), fragments=fragments)

    def preview_policy(self, scope: PolicyScope, body: PolicyBody) -> dict[str, Any]:
        """What would be saved (after the guard), next to what is there now; nothing is written."""
        proposed = self._xml_for(scope, body)
        self._guard(proposed, "policies")
        current = self.apim.get_policy(scope.path)
        return {"scope": scope.path, "current": current, "proposed": proposed, "warnings": _warnings(proposed)}

    def put_policy(self, scope: PolicyScope, body: PolicyBody) -> None:
        mode = body.form.template if body.form else "xml"

        def work() -> None:
            xml = self._xml_for(scope, body)
            self._guard(xml, "policies")
            self.apim.put_policy(scope.path, xml)

        self._write("apim_policy", scope.path, "update", f"{mode} policy", work)

    def delete_policy(self, scope: PolicyScope) -> None:
        if scope.api and scope.operation is None and self.apim.list(f"apis/{scope.api}/operations"):
            raise ValueError(
                f"API {scope.api} still has operations: remove its operations first, so no route is left open"
            )
        self._write("apim_policy", scope.path, "delete", "policy", lambda: self.apim.delete(scope.path))

    def put_fragment(self, name: str, body: PolicyBody) -> None:
        if body.xml is None:
            raise ValueError("fragments are written as XML")
        path = f"policyFragments/{_named(name)}"
        xml = body.xml

        def work() -> None:
            self._guard(xml, "fragment")
            self.apim.put_policy(path, xml)

        self._write("apim_policy", path, "update", "fragment", work)

    def delete_fragment(self, name: str) -> None:
        path = f"policyFragments/{_named(name)}"
        self._write("apim_policy", path, "delete", "fragment", lambda: self.apim.delete(path))

    def put_backend(self, name: str, body: BackendBody) -> None:
        origin = origin_only(f"{body.url.split('://', 1)[0]}://{body.url.split('://', 1)[-1].split('/', 1)[0]}")
        if origin not in {origin_only(a) for a in self.approved()}:
            raise PolicyRejected(f"{origin} is not an approved backend host ({', '.join(self.approved())})")
        path = f"backends/{_named(name)}"
        props = {"url": body.url, "protocol": "http", "description": body.description}
        self._write("apim_backend", path, "update", body.url, lambda: self.apim.put(path, props))

    def delete_backend(self, name: str) -> None:
        path = f"backends/{_named(name)}"
        self._write("apim_backend", path, "delete", "backend", lambda: self.apim.delete(path))

    def put_named_value(self, name: str, body: NamedValueBody) -> None:
        path = f"namedValues/{_named(name)}"
        current = self.apim.get(path)
        if current and (current.get("properties") or {}).get("secret"):
            raise ValueError(f"{name} is a secret named value; change it in Key Vault, not here")
        props = {"displayName": name, "value": body.value, "secret": False}
        self._write("apim_named_value", path, "update", "value changed", lambda: self.apim.put(path, props))

    def delete_named_value(self, name: str) -> None:
        path = f"namedValues/{_named(name)}"
        self._write("apim_named_value", path, "delete", "named value", lambda: self.apim.delete(path))


def _warnings(xml: str) -> list[str]:
    """What an operator should notice before saving: checks this policy does not make itself."""
    notes = []
    if "validate-azure-ad-token" not in xml and "validate-jwt" not in xml:
        notes.append(
            "No token check in this policy: callers are not authenticated here (only by outer scopes, if any)."
        )
    if "kill-switch-global" not in xml:
        notes.append("No kill switch check: the global kill switch will not stop this route at this scope.")
    return notes


def _pick(item: Obj, *keys: str) -> dict[str, Any]:
    props = item.get("properties") or {}
    return {k: props.get(k) for k in keys}
