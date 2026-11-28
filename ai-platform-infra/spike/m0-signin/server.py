"""M0 sign-in spike: stub MCP server protected by Microsoft Entra ID.

Throwaway (plan gate G7). One Streamable HTTP endpoint per server path
`/ai/mcp/<server>` (plan D14), RFC 9728 metadata per path, and Entra v2
token validation. Never deploy to production; never point at real data.

Run:  TENANT_ID=... API_AUDIENCES=... PUBLIC_BASE_URL=https://... python server.py
"""

from __future__ import annotations

import json
import logging
import os
from typing import Any

from starlette.applications import Starlette
from starlette.requests import Request
from starlette.responses import JSONResponse, PlainTextResponse, Response
from starlette.routing import Route

from auth import JwksCache, Principal, TokenError, TokenValidator, extract_bearer
from config import PRM_WELL_KNOWN, SERVER_PATH_PREFIX, Settings, load_settings
from mcp_protocol import RpcOutcome, handle_message, parse_error
from metadata import protected_resource_metadata, www_authenticate

logger = logging.getLogger("m0.stub")


def _log(request: Request, server: str, status: int, outcome: str,
         principal: Principal | None = None, rpc_method: str | None = None) -> None:
    """One line per request. Never includes the token or any header value."""
    who = f" client_id={principal.client_id} kind={principal.kind}" if principal else ""
    logger.info("%s %s server=%s status=%s outcome=%s rpc=%s%s", request.method,
                request.url.path, server, status, outcome, rpc_method or "-", who)


def build_validator(settings: Settings) -> TokenValidator:
    jwks = JwksCache(settings.jwks_url, ttl_seconds=settings.jwks_ttl_seconds)
    return TokenValidator(
        issuer=settings.token_issuer,
        tenant_id=settings.tenant_id,
        audiences=settings.api_audiences,
        jwks=jwks,
        required_scope=settings.required_scope,
        required_role=settings.required_role,
    )


def _challenge(settings: Settings, server: str, status: int, error: str | None) -> Response:
    headers = {"WWW-Authenticate": www_authenticate(settings, server, error)}
    return JSONResponse({"error": error or "unauthorized"}, status_code=status, headers=headers)


def _authenticate(request: Request, settings: Settings, validator: TokenValidator,
                  server: str) -> Principal | Response:
    token = extract_bearer(request.headers.get("authorization"))
    if token is None:
        _log(request, server, 401, "no bearer token")
        return _challenge(settings, server, 401, None)
    try:
        return validator.validate(token)
    except TokenError as exc:
        _log(request, server, exc.status, exc.reason)
        return _challenge(settings, server, exc.status, exc.error)


def _origin_rejected(request: Request, settings: Settings) -> bool:
    origin = request.headers.get("origin")
    return origin is not None and origin not in settings.allowed_origins


def _outcome_response(outcome: RpcOutcome) -> Response:
    if outcome.body is None:
        return Response(status_code=outcome.status)
    return JSONResponse(outcome.body, status_code=outcome.status)


async def _handle_post(request: Request, principal: Principal, server: str) -> Response:
    try:
        message: Any = json.loads(await request.body())
    except (json.JSONDecodeError, UnicodeDecodeError):
        outcome = parse_error()
    else:
        outcome = handle_message(message, request.headers, principal, server)
    _log(request, server, outcome.status, "ok" if outcome.status < 400 else "rpc error",
         principal, outcome.rpc_method)
    return _outcome_response(outcome)


def _mcp_endpoint(settings: Settings, validator: TokenValidator):
    async def endpoint(request: Request) -> Response:
        server = request.path_params["server"]
        if server not in settings.servers:
            _log(request, server, 404, "unknown server")
            return PlainTextResponse("unknown server", status_code=404)
        if _origin_rejected(request, settings):
            _log(request, server, 403, "origin not allowed")
            return PlainTextResponse("origin not allowed", status_code=403)
        principal = _authenticate(request, settings, validator, server)
        if isinstance(principal, Response):
            return principal
        if request.method == "GET":
            _log(request, server, 405, "no standalone stream", principal)
            return Response(status_code=405, headers={"Allow": "POST, DELETE"})
        if request.method == "DELETE":
            _log(request, server, 204, "session end (stateless)", principal)
            return Response(status_code=204)
        return await _handle_post(request, principal, server)

    return endpoint


def _metadata_endpoint(settings: Settings):
    async def endpoint(request: Request) -> Response:
        server = request.path_params["server"]
        if server not in settings.servers:
            _log(request, server, 404, "unknown server metadata")
            return PlainTextResponse("unknown server", status_code=404)
        _log(request, server, 200, "metadata served")
        return JSONResponse(protected_resource_metadata(settings, server))

    return endpoint


async def _healthz(_: Request) -> Response:
    return PlainTextResponse("ok")


def create_app(settings: Settings, validator: TokenValidator) -> Starlette:
    routes = [
        Route(f"{PRM_WELL_KNOWN}{SERVER_PATH_PREFIX}/{{server}}", _metadata_endpoint(settings),
              methods=["GET"]),
        Route(f"{SERVER_PATH_PREFIX}/{{server}}", _mcp_endpoint(settings, validator),
              methods=["GET", "POST", "DELETE"]),
        Route("/healthz", _healthz, methods=["GET"]),
    ]
    return Starlette(routes=routes)


def main() -> None:
    import uvicorn

    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s %(message)s")
    settings = load_settings(os.environ)
    app = create_app(settings, build_validator(settings))
    for server in settings.servers:
        logger.info("serving %s (metadata %s)", settings.resource_url(server),
                    settings.metadata_url(server))
    uvicorn.run(app, host=os.environ.get("HOST", "127.0.0.1"),
                port=int(os.environ.get("PORT", "8000")), access_log=False)


if __name__ == "__main__":
    main()
