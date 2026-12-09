"""The admin API: edit access.yaml, plan, approve, apply; status, history, catalog.

Mounted by the AI platform simulation portal under /api/admin (one local site for
everything), or served on its own by create_app (tests, scripts).

Runs on 127.0.0.1 only. Requests with any other Host header are refused (DNS
rebinding), and every guarded API call needs the per-process session cookie the
page receives (HttpOnly, SameSite=Strict), so other sites in the operator's
browser cannot call it (CSRF). Azure access is the operator's own az login.
"""

import base64
import hashlib
import json
import re
import secrets
from collections.abc import Awaitable, Callable
from pathlib import Path
from typing import Annotated, Any

from fastapi import APIRouter, Body, FastAPI, HTTPException, Request, Response
from fastapi import Path as PathParam
from fastapi.responses import JSONResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel, Field, ValidationError

from admin_ui.apim_live import ApiBody, BackendBody, NamedValueBody, OperationBody, PolicyBody, PolicyScope
from admin_ui.config import (
    APP_KEY_PATTERN,
    GROUP_KEY_PATTERN,
    NAME_PATTERN,
    AccessConfig,
    App,
    ConfigError,
    Group,
    McpServer,
    Model,
)
from admin_ui.engine import ApplyError
from admin_ui.entra_live import (
    AppRoleSpec,
    AssignmentSpec,
    CreateApp,
    ExposeApi,
    GroupSpec,
    Permission,
    Redirects,
    SecretRequest,
)
from admin_ui.http import RestError
from admin_ui.policy_guard import PolicyRejected
from admin_ui.service import ApprovalError, Service

COOKIE = "admin_session"
ALLOWED_HOSTS = {"127.0.0.1", "localhost"}
FINGERPRINT = r"^[0-9a-f]{64}$"
SECTIONS: dict[str, tuple[str, type[BaseModel]]] = {
    "groups": (GROUP_KEY_PATTERN, Group),
    "mcp_servers": (NAME_PATTERN, McpServer),
    "models": (NAME_PATTERN, Model),
    "apps": (APP_KEY_PATTERN, App),
}
INLINE_SCRIPT = re.compile(r"<script(?![^>]*\bsrc=)[^>]*>(.*?)</script>", re.S)


def content_security_policy(static_dir: Path | None) -> str:
    """Scripts from this origin plus exactly the inline scripts of the built pages (by hash)."""
    hashes: set[str] = set()
    if static_dir is not None and static_dir.is_dir():
        for page in static_dir.rglob("*.html"):
            for match in INLINE_SCRIPT.finditer(page.read_text(errors="replace")):
                digest = base64.b64encode(hashlib.sha256(match.group(1).encode()).digest()).decode()
                hashes.add(f"'sha256-{digest}'")
    scripts = " ".join(["'self'", *sorted(hashes)])
    return (
        f"default-src 'self'; script-src {scripts}; style-src 'self' 'unsafe-inline'; "
        "img-src 'self' data:; frame-ancestors 'none'; base-uri 'none'; form-action 'self'"
    )


class ApplyRequest(BaseModel):
    fingerprint: str
    confirm_deletes: bool = False
    rebuild: bool = False


def install_guard(
    app: FastAPI,
    token: str,
    api_prefixes: tuple[str, ...] = ("/api/",),
    static_dir: Path | None = None,
) -> None:
    """Host check on everything; session cookie on the given API prefixes; the cookie is handed
    out with every page (non-API) response; security headers everywhere."""
    policy = content_security_policy(static_dir)

    @app.middleware("http")
    async def guard(request: Request, call_next: Callable[[Request], Awaitable[Response]]) -> Response:
        host = (request.headers.get("host") or "").rsplit(":", 1)[0]
        if host not in ALLOWED_HOSTS:
            return JSONResponse({"error": "host not allowed"}, status_code=403)
        path = request.url.path
        guarded = path.startswith(api_prefixes)
        if guarded and not secrets.compare_digest(request.cookies.get(COOKIE, ""), token):
            return JSONResponse({"error": "no session: reload the page"}, status_code=401)
        response = await call_next(request)
        if not path.startswith("/api/"):
            response.set_cookie(COOKIE, token, httponly=True, samesite="strict", secure=False, path="/")
        response.headers["X-Content-Type-Options"] = "nosniff"
        response.headers["X-Frame-Options"] = "DENY"
        response.headers["Content-Security-Policy"] = policy
        return response


def install_error_handlers(app: FastAPI) -> None:
    @app.exception_handler(ConfigError)
    async def config_error(_r: Request, error: ConfigError) -> JSONResponse:
        return JSONResponse({"error": str(error)}, status_code=400)

    @app.exception_handler(ApprovalError)
    async def approval_error(_r: Request, error: ApprovalError) -> JSONResponse:
        return JSONResponse({"error": str(error)}, status_code=403)

    @app.exception_handler(PolicyRejected)
    async def policy_rejected(_r: Request, error: PolicyRejected) -> JSONResponse:
        return JSONResponse({"error": str(error)}, status_code=400)

    @app.exception_handler(PermissionError)
    async def forbidden(_r: Request, error: PermissionError) -> JSONResponse:
        return JSONResponse({"error": str(error)}, status_code=403)

    @app.exception_handler(ValueError)
    async def invalid(_r: Request, error: ValueError) -> JSONResponse:
        return JSONResponse({"error": str(error)}, status_code=400)

    @app.exception_handler(LookupError)
    async def not_found(_r: Request, error: LookupError) -> JSONResponse:
        return JSONResponse({"error": str(error).strip("'")}, status_code=404)

    @app.exception_handler(RestError)
    async def azure_refused(_r: Request, error: RestError) -> JSONResponse:
        # APIM and Graph validation messages are what the operator needs to fix the input.
        status = 400 if 400 <= error.status < 500 else 502
        return JSONResponse({"error": f"Azure refused it: {_azure_message(error.body)}"}, status_code=status)

    @app.exception_handler(ApplyError)
    async def apply_error(_r: Request, error: ApplyError) -> JSONResponse:
        done = [c.view() for c in error.done]
        failed = error.failed.view() if error.failed else None
        return JSONResponse({"error": str(error), "done": done, "failed": failed}, status_code=409)


def admin_router(service: Service) -> APIRouter:
    router = APIRouter()

    @router.get("/config")
    def get_config() -> dict[str, Any]:
        return {
            "environment": service.workspace.env,
            "platform": service.platform().model_dump(mode="json", by_alias=True),
            "access": service.access().model_dump(mode="json"),
        }

    @router.get("/status")
    def status() -> dict[str, Any]:
        return service.status()

    @router.get("/history")
    def history() -> list[dict[str, Any]]:
        return service.history()

    @router.get("/catalog")
    def catalog() -> dict[str, Any]:
        return {"deployments": sorted(service.tf().deployments)}

    @router.put("/config/{section}/{name}")
    def put_item(section: str, name: str, item: Annotated[dict[str, Any], Body()]) -> dict[str, Any]:
        model = _section(section, name)
        try:
            value = model.model_validate(item)
        except ValidationError as error:
            raise HTTPException(422, _errors(error)) from error
        data = service.access().model_dump(mode="json")
        updated = {**data, section: {**data[section], name: value.model_dump(mode="json")}}
        service.save_access(AccessConfig.model_validate(updated))
        return {"saved": f"{section}/{name}"}

    @router.delete("/config/{section}/{name}")
    def delete_item(section: str, name: str) -> dict[str, Any]:
        _section(section, name)
        data = service.access().model_dump(mode="json")
        if name not in data[section]:
            raise HTTPException(404, f"no {section} entry {name}")
        updated = {**data, section: {k: v for k, v in data[section].items() if k != name}}
        service.save_access(AccessConfig.model_validate(updated))
        return {"deleted": f"{section}/{name}"}

    @router.post("/plan")
    def make_plan(rebuild: bool = False) -> dict[str, Any]:
        """Rebuild only (rebuild=true): the config against live Entra and APIM."""
        return service.plan(rebuild=rebuild).view()

    @router.post("/requests/{fingerprint}")
    def request_approval(fingerprint: Annotated[str, PathParam(pattern=FINGERPRINT)]) -> dict[str, Any]:
        return service.request_approval(fingerprint)

    @router.post("/requests/{fingerprint}/approve")
    def approve(fingerprint: Annotated[str, PathParam(pattern=FINGERPRINT)]) -> dict[str, Any]:
        return service.approve(fingerprint)

    @router.post("/apply")
    def apply(body: ApplyRequest) -> dict[str, Any]:
        done = service.apply(body.fingerprint, body.confirm_deletes, rebuild=body.rebuild)
        return {"applied": [c.view() for c in done]}

    @router.get("/outputs")
    def outputs() -> dict[str, Any]:
        path = service.workspace.outputs
        if not path.is_file():
            raise HTTPException(404, "not applied yet")
        data: dict[str, Any] = json.loads(path.read_text())
        return data

    @router.post("/outputs/refresh")
    def refresh_outputs() -> dict[str, Any]:
        """state/<env>/outputs.json from live Entra and APIM (deploy.sh and the scripts read it)."""
        return service.write_outputs()

    router.include_router(apim_router(service), prefix="/apim")
    router.include_router(entra_router(service), prefix="/entra")
    return router


def apim_router(service: Service) -> APIRouter:
    """Live APIM: every write goes straight to APIM, validated, guarded and audited."""
    router = APIRouter()
    live = service.apim_live

    @router.get("")
    def overview() -> dict[str, Any]:
        return live().overview()

    @router.get("/apis/{name}")
    def api_detail(name: str) -> dict[str, Any]:
        return live().api_detail(name)

    @router.put("/apis/{name}")
    def put_api(name: str, body: ApiBody) -> dict[str, str]:
        live().put_api(name, body)
        return {"saved": name}

    @router.delete("/apis/{name}")
    def delete_api(name: str) -> dict[str, str]:
        live().delete_api(name)
        return {"deleted": name}

    @router.put("/apis/{api}/operations/{name}")
    def put_operation(api: str, name: str, body: OperationBody) -> dict[str, str]:
        live().put_operation(api, name, body)
        return {"saved": f"{api}/{name}"}

    @router.delete("/apis/{api}/operations/{name}")
    def delete_operation(api: str, name: str) -> dict[str, str]:
        live().delete_operation(api, name)
        return {"deleted": f"{api}/{name}"}

    def scope(api: str | None, operation: str | None) -> PolicyScope:
        try:
            return PolicyScope(api=api, operation=operation)
        except ValidationError as error:
            raise HTTPException(422, _errors(error)) from error

    @router.get("/policy")
    def get_policy(api: str | None = None, operation: str | None = None) -> dict[str, Any]:
        return live().get_policy(scope(api, operation))

    @router.post("/policy/preview")
    def preview_policy(body: PolicyBody, api: str | None = None, operation: str | None = None) -> dict[str, Any]:
        return live().preview_policy(scope(api, operation), body)

    @router.put("/policy")
    def put_policy(body: PolicyBody, api: str | None = None, operation: str | None = None) -> dict[str, str]:
        target = scope(api, operation)
        live().put_policy(target, body)
        return {"saved": target.path}

    @router.delete("/policy")
    def delete_policy(api: str | None = None, operation: str | None = None) -> dict[str, str]:
        target = scope(api, operation)
        live().delete_policy(target)
        return {"deleted": target.path}

    @router.get("/fragments/{name}")
    def get_fragment(name: str) -> dict[str, Any]:
        return {"name": name, "xml": live().get_fragment(name)}

    @router.put("/fragments/{name}")
    def put_fragment(name: str, body: PolicyBody) -> dict[str, str]:
        live().put_fragment(name, body)
        return {"saved": name}

    @router.delete("/fragments/{name}")
    def delete_fragment(name: str) -> dict[str, str]:
        live().delete_fragment(name)
        return {"deleted": name}

    @router.put("/backends/{name}")
    def put_backend(name: str, body: BackendBody) -> dict[str, str]:
        live().put_backend(name, body)
        return {"saved": name}

    @router.delete("/backends/{name}")
    def delete_backend(name: str) -> dict[str, str]:
        live().delete_backend(name)
        return {"deleted": name}

    @router.put("/named-values/{name}")
    def put_named_value(name: str, body: NamedValueBody) -> dict[str, str]:
        live().put_named_value(name, body)
        return {"saved": name}

    @router.delete("/named-values/{name}")
    def delete_named_value(name: str) -> dict[str, str]:
        live().delete_named_value(name)
        return {"deleted": name}

    return router


Oid = Annotated[str, PathParam(pattern=r"^[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}$")]
KeyId = Oid


class UserRef(BaseModel):
    user: str = Field(min_length=3, max_length=254)


class PermissionsBody(BaseModel):
    permissions: list[Permission]


class RolesBody(BaseModel):
    roles: list[AppRoleSpec]


class EnterpriseBody(BaseModel):
    assignment_required: bool


class DescriptionBody(BaseModel):
    description: str = Field(min_length=1, max_length=900)


def entra_router(service: Service) -> APIRouter:
    """Live Entra: app registrations, enterprise apps, secrets to Key Vault, groups. Audited writes."""
    router = APIRouter()
    live = service.entra_live

    @router.get("/apps")
    def apps() -> list[dict[str, Any]]:
        return live().apps()

    @router.post("/apps")
    def create_app(body: CreateApp) -> Any:
        return live().create_app(body)

    @router.get("/permission-options")
    def permission_options() -> dict[str, dict[str, list[str]]]:
        return live().permission_options()

    @router.get("/apps/{oid}")
    def app(oid: Oid) -> dict[str, Any]:
        return live().app(oid)

    @router.delete("/apps/{oid}")
    def delete_app(oid: Oid) -> dict[str, str]:
        live().delete_app(oid)
        return {"deleted": oid}

    @router.put("/apps/{oid}/redirects")
    def redirects(oid: Oid, body: Redirects) -> dict[str, str]:
        live().set_redirects(oid, body)
        return {"saved": "redirects"}

    @router.put("/apps/{oid}/permissions")
    def permissions(oid: Oid, body: PermissionsBody) -> dict[str, str]:
        live().set_permissions(oid, body.permissions)
        return {"saved": "permissions"}

    @router.put("/apps/{oid}/api")
    def expose_api(oid: Oid, body: ExposeApi) -> dict[str, str]:
        live().expose_api(oid, body)
        return {"saved": "api"}

    @router.put("/apps/{oid}/roles")
    def roles(oid: Oid, body: RolesBody) -> dict[str, str]:
        live().set_app_roles(oid, body.roles)
        return {"saved": "roles"}

    @router.post("/apps/{oid}/owners")
    def add_owner(oid: Oid, body: UserRef) -> dict[str, str]:
        live().add_owner(oid, body.user)
        return {"added": body.user}

    @router.delete("/apps/{oid}/owners/{owner}")
    def remove_owner(oid: Oid, owner: Oid) -> dict[str, str]:
        live().remove_owner(oid, owner)
        return {"removed": owner}

    @router.post("/apps/{oid}/secrets")
    def create_secret(oid: Oid, body: SecretRequest) -> dict[str, Any]:
        return live().create_secret(oid, body)

    @router.delete("/apps/{oid}/secrets/{key_id}")
    def remove_secret(oid: Oid, key_id: KeyId) -> dict[str, str]:
        live().remove_secret(oid, key_id)
        return {"removed": key_id}

    @router.put("/apps/{oid}/enterprise")
    def enterprise(oid: Oid, body: EnterpriseBody) -> dict[str, str]:
        live().set_assignment_required(oid, body.assignment_required)
        return {"saved": "enterprise"}

    @router.post("/apps/{oid}/assignments")
    def assign(oid: Oid, body: AssignmentSpec) -> Any:
        return live().assign(oid, body)

    @router.delete("/apps/{oid}/assignments/{assignment}")
    def unassign(oid: Oid, assignment: str = PathParam(pattern=r"^[A-Za-z0-9_-]{1,100}$")) -> dict[str, str]:
        live().unassign(oid, assignment)
        return {"removed": assignment}

    @router.post("/apps/{oid}/consent")
    def consent(oid: Oid) -> dict[str, list[str]]:
        return live().grant_consent(oid)

    @router.delete("/apps/{oid}/consent")
    def revoke_consent(oid: Oid) -> dict[str, str]:
        live().revoke_consent(oid)
        return {"revoked": oid}

    @router.get("/groups")
    def groups() -> list[dict[str, Any]]:
        return live().groups()

    @router.post("/groups")
    def create_group(body: GroupSpec) -> Any:
        return live().create_group(body)

    @router.get("/groups/{gid}")
    def group(gid: Oid) -> dict[str, Any]:
        return live().group(gid)

    @router.patch("/groups/{gid}")
    def update_group(gid: Oid, body: DescriptionBody) -> dict[str, str]:
        live().update_group(gid, body.description)
        return {"saved": gid}

    @router.delete("/groups/{gid}")
    def delete_group(gid: Oid) -> dict[str, str]:
        live().delete_group(gid)
        return {"deleted": gid}

    @router.post("/groups/{gid}/members")
    def add_member(gid: Oid, body: UserRef) -> dict[str, str]:
        live().add_member(gid, body.user)
        return {"added": body.user}

    @router.delete("/groups/{gid}/members/{uid}")
    def remove_member(gid: Oid, uid: Oid) -> dict[str, str]:
        live().remove_member(gid, uid)
        return {"removed": uid}

    @router.get("/lookup")
    def lookup(user: str) -> dict[str, Any]:
        person = service.directory().resolve_user(user)
        return {"found": False} if person is None else {"found": True, **person}

    return router


def _azure_message(body: str) -> str:
    try:
        error = json.loads(body).get("error") or {}
    except (ValueError, AttributeError):
        return body[:300]
    details = "; ".join(d.get("message", "") for d in error.get("details") or [] if isinstance(d, dict))
    return (f"{error.get('message', '')} {details}").strip()[:500] or body[:300]


def create_app(service: Service, static_dir: Path | None = None, session: str | None = None) -> FastAPI:
    """The admin API on its own under /api (plus static pages, if given)."""
    app = FastAPI(title="AI platform admin API", docs_url=None, redoc_url=None, openapi_url=None)
    install_error_handlers(app)
    install_guard(app, session or secrets.token_urlsafe(32), ("/api/",), static_dir)
    app.include_router(admin_router(service), prefix="/api")
    if static_dir is not None and static_dir.is_dir():
        app.mount("/", StaticFiles(directory=static_dir, html=True), name="ui")
    return app


def _section(section: str, name: str) -> type[BaseModel]:
    if section not in SECTIONS:
        raise HTTPException(404, f"no section {section}")
    pattern, model = SECTIONS[section]
    if not re.fullmatch(pattern, name):
        raise HTTPException(422, f"{name!r} does not match {pattern}")
    return model


def _errors(error: ValidationError) -> list[dict[str, Any]]:
    return [{"loc": list(e["loc"]), "msg": e["msg"]} for e in error.errors()]
