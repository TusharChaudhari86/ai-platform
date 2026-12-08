"""The local admin UI's API: edit access.yaml, plan, approve, apply.

Runs on 127.0.0.1 only. Requests with any other Host header are refused (DNS
rebinding), and every /api call needs the per-process session cookie the page
receives (HttpOnly, SameSite=Strict), so other sites in the operator's browser
cannot call it (CSRF). Azure access is the operator's own az login.
"""

import base64
import hashlib
import json
import re
import secrets
from collections.abc import Awaitable, Callable
from pathlib import Path
from typing import Annotated, Any

from fastapi import Body, FastAPI, HTTPException, Request, Response
from fastapi import Path as PathParam
from fastapi.responses import JSONResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel, ValidationError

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
from admin_ui.service import ApprovalError, Service

COOKIE = "admin_session"
ALLOWED_HOSTS = {"127.0.0.1", "localhost"}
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


def create_app(service: Service, static_dir: Path | None = None, session: str | None = None) -> FastAPI:
    token = session or secrets.token_urlsafe(32)
    policy = content_security_policy(static_dir)
    app = FastAPI(title="AI platform admin UI", docs_url=None, redoc_url=None, openapi_url=None)

    @app.middleware("http")
    async def guard(request: Request, call_next: Callable[[Request], Awaitable[Response]]) -> Response:
        host = (request.headers.get("host") or "").rsplit(":", 1)[0]
        if host not in ALLOWED_HOSTS:
            return JSONResponse({"error": "host not allowed"}, status_code=403)
        is_api = request.url.path.startswith("/api/")
        if is_api and not secrets.compare_digest(request.cookies.get(COOKIE, ""), token):
            return JSONResponse({"error": "no session: reload the page"}, status_code=401)
        response = await call_next(request)
        if not request.url.path.startswith("/api/"):
            response.set_cookie(COOKIE, token, httponly=True, samesite="strict", secure=False, path="/")
        response.headers["X-Content-Type-Options"] = "nosniff"
        response.headers["X-Frame-Options"] = "DENY"
        response.headers["Content-Security-Policy"] = policy
        return response

    @app.exception_handler(ConfigError)
    async def config_error(_r: Request, error: ConfigError) -> JSONResponse:
        return JSONResponse({"error": str(error)}, status_code=400)

    @app.exception_handler(ApprovalError)
    async def approval_error(_r: Request, error: ApprovalError) -> JSONResponse:
        return JSONResponse({"error": str(error)}, status_code=403)

    @app.exception_handler(ApplyError)
    async def apply_error(_r: Request, error: ApplyError) -> JSONResponse:
        done = [c.view() for c in error.done]
        failed = error.failed.view() if error.failed else None
        return JSONResponse({"error": str(error), "done": done, "failed": failed}, status_code=409)

    @app.get("/api/config")
    def get_config() -> dict[str, Any]:
        return {
            "environment": service.workspace.env,
            "platform": service.platform().model_dump(mode="json", by_alias=True),
            "access": service.access().model_dump(mode="json"),
        }

    @app.put("/api/config/{section}/{name}")
    def put_item(section: str, name: str, item: Annotated[dict[str, Any], Body()]) -> dict[str, Any]:
        model = _section(section, name)[1]
        try:
            value = model.model_validate(item)
        except ValidationError as error:
            raise HTTPException(422, _errors(error)) from error
        data = service.access().model_dump(mode="json")
        updated = {**data, section: {**data[section], name: value.model_dump(mode="json")}}
        service.save_access(AccessConfig.model_validate(updated))
        return {"saved": f"{section}/{name}"}

    @app.delete("/api/config/{section}/{name}")
    def delete_item(section: str, name: str) -> dict[str, Any]:
        _section(section, name)
        data = service.access().model_dump(mode="json")
        if name not in data[section]:
            raise HTTPException(404, f"no {section} entry {name}")
        updated = {**data, section: {k: v for k, v in data[section].items() if k != name}}
        service.save_access(AccessConfig.model_validate(updated))
        return {"deleted": f"{section}/{name}"}

    @app.post("/api/plan")
    def make_plan() -> dict[str, Any]:
        return service.plan().view()

    @app.post("/api/requests/{fingerprint}")
    def request_approval(fingerprint: Annotated[str, PathParam(pattern=r"^[0-9a-f]{64}$")]) -> dict[str, Any]:
        return service.request_approval(fingerprint)

    @app.post("/api/requests/{fingerprint}/approve")
    def approve(fingerprint: Annotated[str, PathParam(pattern=r"^[0-9a-f]{64}$")]) -> dict[str, Any]:
        return service.approve(fingerprint)

    @app.post("/api/apply")
    def apply(body: ApplyRequest) -> dict[str, Any]:
        done = service.apply(body.fingerprint, body.confirm_deletes)
        return {"applied": [c.view() for c in done]}

    @app.get("/api/outputs")
    def outputs() -> dict[str, Any]:
        path = service.workspace.outputs
        if not path.is_file():
            raise HTTPException(404, "not applied yet")
        data: dict[str, Any] = json.loads(path.read_text())
        return data

    if static_dir is not None and static_dir.is_dir():
        app.mount("/", StaticFiles(directory=static_dir, html=True), name="ui")
    return app


def _section(section: str, name: str) -> tuple[str, type[BaseModel]]:
    import re

    if section not in SECTIONS:
        raise HTTPException(404, f"no section {section}")
    pattern, model = SECTIONS[section]
    if not re.fullmatch(pattern, name):
        raise HTTPException(422, f"{name!r} does not match {pattern}")
    return pattern, model


def _errors(error: ValidationError) -> list[dict[str, Any]]:
    return [{"loc": list(e["loc"]), "msg": e["msg"]} for e in error.errors()]
