"""Stand-in for the platform's APIM APIs. It follows the policy templates in
modules/apim_ai_gateway/policies/ step by step, but it is Python, not the policy
XML: it proves the design, not that the XML parses. The first DEV apply does that.

auth fragment  strip X-Aiplat-*, validate token, delegated vs app-only, kill switch
MCP API        anonymous metadata; mcp.invoke / Mcp.Invoke; per-user or per-app
               rate limit; stamp X-Aiplat-Killed and X-Aiplat-Request-Id; no retries
LLM API        tier from scp or roles; refuse and log when killed; token limit per
               client; caller token replaced by APIM's identity; metadata-only audit
"""

from __future__ import annotations

import logging
import time
import uuid
from dataclasses import dataclass, field
from datetime import datetime, timezone
from typing import Any, Callable

import httpx
from starlette.applications import Starlette
from starlette.requests import Request
from starlette.responses import JSONResponse, Response
from starlette.routing import Route

from harness.audit import LocalEventHubs, SendFailed
from harness.tokens import Caller, TokenRejected, Validator, bearer

logger = logging.getLogger("local.apim")

LLM_HUB = "llm-audit"
WINDOW_SECONDS = 60
APIM_IDENTITY_TOKEN = "Bearer apim-managed-identity"
HOP_HEADERS = {"host", "content-length", "connection", "transfer-encoding"}

Clock = Callable[[], float]


@dataclass
class NamedValues:
    """`aiplat-<env>-kill-switch` and `-kill-list`. On-call changes them at runtime."""

    kill_switch: str = "off"
    kill_list: str = ""

    def killed(self, client_id: str, server: str | None) -> bool:
        if self.kill_switch.strip().lower() == "on":
            return True
        # Same as the policy: Replace(" ", ""), lower case, exact match between commas.
        entries = {e for e in self.kill_list.replace(" ", "").lower().split(",") if e}
        return client_id in entries or (server is not None and server.lower() in entries)


@dataclass(frozen=True)
class ApimConfig:
    name_prefix: str = "aiplat-dev"
    path_prefix: str = "dev"
    public_base_url: str = "https://ai.example.test"
    user_calls_per_minute: int = 60
    app_calls_per_minute: int = 600
    standard_tpm: int = 20_000
    high_tpm: int = 100_000


@dataclass
class WindowCounter:
    """Fixed one-minute windows per key, like rate-limit-by-key and llm-token-limit."""

    clock: Clock = time.monotonic
    _counts: dict[str, tuple[int, float]] = field(default_factory=dict)

    def used(self, key: str) -> float:
        window = int(self.clock() // WINDOW_SECONDS)
        current_window, used = self._counts.get(key, (window, 0))
        return used if current_window == window else 0

    def add(self, key: str, amount: float) -> None:
        window = int(self.clock() // WINDOW_SECONDS)
        self._counts[key] = (window, self.used(key) + amount)


@dataclass(frozen=True)
class Authenticated:
    caller: Caller
    request_id: str
    killed: bool


def _forward_headers(request: Request) -> dict[str, str]:
    """Never trust identity or kill headers from the caller."""
    return {k: v for k, v in request.headers.items()
            if not k.lower().startswith("x-aiplat-") and k.lower() not in HOP_HEADERS}


def _tier(caller: Caller) -> str:
    if caller.delegated:
        if "llm.invoke.high" in caller.scopes:
            return "high"
        return "standard" if "llm.invoke.standard" in caller.scopes else "none"
    if "Llm.Invoke.High" in caller.roles:
        return "high"
    return "standard" if "Llm.Invoke.Standard" in caller.roles else "none"


def _usage(response: httpx.Response) -> int:
    """Total tokens from a JSON completion; 0 when absent or not JSON (streaming
    usage is not simulated)."""
    try:
        usage = response.json().get("usage") or {}
    except (ValueError, AttributeError):
        return 0
    total = usage.get("total_tokens", 0) if isinstance(usage, dict) else 0
    return total if isinstance(total, int) else 0


class Apim:
    def __init__(self, config: ApimConfig, validator: Validator, named_values: NamedValues,
                 mcp_backend: httpx.AsyncClient, llm_backend: httpx.AsyncClient,
                 hubs: LocalEventHubs, clock: Clock = time.monotonic) -> None:
        self._config = config
        self._validator = validator
        self.named_values = named_values
        self._mcp = mcp_backend
        self._llm = llm_backend
        self._hubs = hubs
        self._calls = WindowCounter(clock)
        self._tokens = WindowCounter(clock)
        self.dropped_audit_events = 0

    # auth fragment -------------------------------------------------------
    def _authenticate(self, request: Request, server: str | None) -> Authenticated | None:
        token = bearer(request.headers.get("authorization"))
        if token is None:
            return None
        try:
            caller = self._validator.validate(token)
        except TokenRejected as exc:
            logger.info("token rejected: %s", exc.reason)
            return None
        killed = self.named_values.killed(caller.client_id, server)
        return Authenticated(caller, str(uuid.uuid4()), killed)

    # MCP API -------------------------------------------------------------
    def _unauthorized(self, server: str) -> Response:
        metadata = (f"{self._config.public_base_url}/{self._config.path_prefix}/ai/mcp/"
                    f"{server}/.well-known/oauth-protected-resource")
        return Response(status_code=401,
                        headers={"WWW-Authenticate": f'Bearer resource_metadata="{metadata}"'})

    def _rate_limited(self, caller: Caller) -> bool:
        if caller.delegated:
            key, limit = f"user:{caller.oid}", self._config.user_calls_per_minute
        else:
            key, limit = f"app:{caller.client_id}", self._config.app_calls_per_minute
        if self._calls.used(key) >= limit:
            return True
        self._calls.add(key, 1)
        return False

    async def mcp_metadata(self, request: Request) -> Response:
        server = request.path_params["server"]
        upstream = await self._mcp.get(f"/ai/mcp/{server}/.well-known/oauth-protected-resource")
        return Response(upstream.content, status_code=upstream.status_code,
                        media_type="application/json")

    async def mcp(self, request: Request) -> Response:
        server = request.path_params["server"]
        auth = self._authenticate(request, server)
        if auth is None:
            return self._unauthorized(server)
        if not auth.caller.has("mcp.invoke", "Mcp.Invoke"):
            return Response(status_code=403)
        if self._rate_limited(auth.caller):
            return Response(status_code=429, headers={"Retry-After": str(WINDOW_SECONDS)})
        headers = {**_forward_headers(request),
                   "x-aiplat-killed": "true" if auth.killed else "false",
                   "x-aiplat-request-id": auth.request_id}
        upstream = await self._mcp.request(request.method, f"/ai/mcp/{server}",
                                           content=await request.body(), headers=headers)
        return Response(upstream.content, status_code=upstream.status_code,
                        headers={k: v for k, v in upstream.headers.items()
                                 if k.lower() not in HOP_HEADERS})

    # LLM API -------------------------------------------------------------
    def _audit(self, auth: Authenticated, **fields: Any) -> None:
        event = {"requestId": auth.request_id,
                 "timestamp": datetime.now(timezone.utc).isoformat(),
                 "clientId": auth.caller.client_id, "callerOid": auth.caller.oid, **fields}
        try:
            self._hubs.send(LLM_HUB, event)
        except SendFailed as exc:
            # log-to-eventhub does not fail the call; the lost event must still be visible.
            self.dropped_audit_events += 1
            logger.error("llm audit event dropped request=%s: %s", auth.request_id, exc)

    async def llm(self, request: Request) -> Response:
        auth = self._authenticate(request, None)
        if auth is None:
            return Response(status_code=401)
        tier = _tier(auth.caller)
        if auth.killed:
            self._audit(auth, decision="killed")
            return Response(status_code=403)
        if tier == "none":
            return Response(status_code=403)
        limit = self._config.high_tpm if tier == "high" else self._config.standard_tpm
        if self._tokens.used(auth.caller.client_id) >= limit:
            return Response(status_code=429, headers={"Retry-After": str(WINDOW_SECONDS)})
        headers = {**_forward_headers(request), "authorization": APIM_IDENTITY_TOKEN}
        path = request.path_params["rest"]
        upstream = await self._llm.post(f"/openai/{path}", content=await request.body(),
                                        headers=headers)
        if upstream.status_code == 200:
            self._tokens.add(auth.caller.client_id, _usage(upstream))
        self._audit(auth, delegated=auth.caller.delegated, tier=tier,
                    operation=f"POST {request.url.path}", status=upstream.status_code,
                    decision="forwarded")
        return Response(upstream.content, status_code=upstream.status_code,
                        media_type="application/json")

    def app(self) -> Starlette:
        mcp_base = f"/{self._config.path_prefix}/ai/mcp/{{server}}"
        return Starlette(routes=[
            Route(f"{mcp_base}/.well-known/oauth-protected-resource", self.mcp_metadata,
                  methods=["GET"]),
            Route(mcp_base, self.mcp, methods=["GET", "POST", "DELETE"]),
            Route(f"/{self._config.path_prefix}/ai/llm/{{rest:path}}", self.llm,
                  methods=["POST"]),
        ])
