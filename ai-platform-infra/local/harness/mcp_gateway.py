"""Stand-in for the `mcp-gateway` service (plan D8, §4): four stages in one process.

1 Capture and kill switch: record the request before any check, refuse when
  APIM stamped `X-Aiplat-Killed: true`, record the response on the way back.
2 Server access: API-key servers check the caller's entitlement.
3 Policy: Varonis on tool arguments and tool results. On timeout read tools
  fail open and write tools fail closed; unclassified tools count as write;
  a deny or an error never fails open (D12).
4 Server credentials: on-behalf-of token for the user, or a vendor secret.

Tokens and credentials never reach the capture events.
"""

from __future__ import annotations

import asyncio
import json
import logging
from dataclasses import dataclass, field
from datetime import datetime, timezone
from typing import Any, Literal, Mapping

import httpx
from starlette.applications import Starlette
from starlette.requests import Request
from starlette.responses import JSONResponse, Response
from starlette.routing import Route

from harness.audit import CaptureUnavailable, CaptureWriter
from harness.tokens import Caller, TokenRejected, Validator, bearer

logger = logging.getLogger("local.mcp_gateway")

MCP_HUB = "mcp-exchanges"
POLICY_BLOCKED = -32001

ToolClass = Literal["read", "write"]


@dataclass(frozen=True)
class ServerEntry:
    name: str
    credential: Literal["obo", "vendor_token"]
    tools: Mapping[str, ToolClass]
    upstream: httpx.AsyncClient
    vault_secret: str | None = None
    entitled: frozenset[str] | None = None

    def tool_class(self, tool: str) -> ToolClass:
        return self.tools.get(tool, "write")


@dataclass(frozen=True)
class GatewayConfig:
    public_base_url: str
    path_prefix: str
    issuer: str
    identifier_uri: str
    varonis_timeout_seconds: float = 0.5


@dataclass(frozen=True)
class Verdict:
    direction: str
    allowed: bool
    reason: str

    def as_dict(self) -> dict[str, Any]:
        return {"direction": self.direction, "allowed": self.allowed, "reason": self.reason}


@dataclass
class Exchange:
    request_id: str
    server: str
    caller: Caller
    message: dict[str, Any]
    verdicts: list[Verdict] = field(default_factory=list)

    @property
    def params(self) -> dict[str, Any]:
        params = self.message.get("params")
        return params if isinstance(params, dict) else {}

    @property
    def tool(self) -> str | None:
        if self.message.get("method") != "tools/call":
            return None
        return str(self.params.get("name", ""))

    def event(self, phase: str, **extra: Any) -> dict[str, Any]:
        return {
            "requestId": self.request_id,
            "phase": phase,
            "timestamp": datetime.now(timezone.utc).isoformat(),
            "server": self.server,
            "clientId": self.caller.client_id,
            "callerOid": self.caller.oid,
            "delegated": self.caller.delegated,
            "rpcMethod": self.message.get("method"),
            "tool": self.tool,
            "verdicts": [v.as_dict() for v in self.verdicts],
            **extra,
        }


class Refused(Exception):
    def __init__(self, status: int, reason: str, rpc_code: int = POLICY_BLOCKED) -> None:
        super().__init__(reason)
        self.status = status
        self.reason = reason
        self.rpc_code = rpc_code


class Gateway:
    def __init__(self, config: GatewayConfig, validator: Validator,
                 servers: Mapping[str, ServerEntry], capture: CaptureWriter,
                 varonis: httpx.AsyncClient, vault: Mapping[str, str]) -> None:
        self._config = config
        self._validator = validator
        self._servers = dict(servers)
        self._capture = capture
        self._varonis = varonis
        self._vault = dict(vault)

    # Stage 3: policy -------------------------------------------------------
    async def _check(self, direction: str, server: ServerEntry, tool: str,
                     payload: Any) -> Verdict:
        body = {"direction": direction, "server": server.name, "tool": tool, "payload": payload}
        try:
            response = await asyncio.wait_for(
                self._varonis.post("/v1/check", json=body),
                timeout=self._config.varonis_timeout_seconds,
            )
        except (asyncio.TimeoutError, httpx.TimeoutException):
            fail_open = server.tool_class(tool) == "read"
            reason = "timeout_fail_open" if fail_open else "timeout_fail_closed"
            logger.warning("varonis timeout server=%s tool=%s applied=%s", server.name, tool, reason)
            return Verdict(direction, fail_open, reason)
        except httpx.HTTPError as exc:
            logger.error("varonis error server=%s tool=%s: %s", server.name, tool, exc)
            return Verdict(direction, False, "error")
        if response.status_code != 200:
            return Verdict(direction, False, "error")
        allowed = response.json().get("verdict") == "allow"
        return Verdict(direction, allowed, "allow" if allowed else "deny")

    # Stage 2 and 4 ---------------------------------------------------------
    def _access_and_credential(self, server: ServerEntry, caller: Caller) -> str:
        if server.credential == "vendor_token":
            if server.entitled is not None and not (
                {caller.client_id, caller.oid} & server.entitled
            ):
                raise Refused(403, "caller not entitled to this server")
            secret = self._vault.get(server.vault_secret or "")
            if not secret:
                raise Refused(502, "server credential missing from vault", -32603)
            return f"Bearer {secret}"
        if not caller.delegated:
            raise Refused(403, "on-behalf-of needs a signed-in user")
        # Simulated on-behalf-of exchange: a token for this user and server only.
        return f"Bearer obo.{server.name}.{caller.oid}"

    def _record(self, exchange: Exchange, phase: str, **extra: Any) -> None:
        self._capture.write(MCP_HUB, exchange.event(phase, **extra))

    async def _proxy(self, server: ServerEntry, exchange: Exchange,
                     credential: str) -> dict[str, Any]:
        try:
            response = await server.upstream.post(
                "/mcp", json=exchange.message,
                headers={"authorization": credential, "x-aiplat-request-id": exchange.request_id},
            )
            reply = response.json()
        except (httpx.HTTPError, ValueError) as exc:
            logger.error("upstream %s failed: %s", server.name, exc)
            raise Refused(502, "upstream server error", -32603) from exc
        if response.status_code != 200 or not isinstance(reply, dict):
            logger.error("upstream %s answered %s", server.name, response.status_code)
            raise Refused(502, "upstream server error", -32603)
        return reply

    async def _run(self, server: ServerEntry, exchange: Exchange) -> dict[str, Any]:
        credential = self._access_and_credential(server, exchange.caller)
        tool = exchange.tool
        if tool is not None:
            verdict = await self._check("request", server, tool, exchange.params.get("arguments"))
            exchange.verdicts.append(verdict)
            if not verdict.allowed:
                raise Refused(403, f"blocked by policy ({verdict.reason})")
        reply = await self._proxy(server, exchange, credential)
        if tool is not None:
            verdict = await self._check("response", server, tool, reply.get("result"))
            exchange.verdicts.append(verdict)
            if not verdict.allowed:
                raise Refused(403, f"result blocked by policy ({verdict.reason})")
        return reply

    # HTTP ------------------------------------------------------------------
    async def mcp(self, request: Request) -> Response:
        """Unknown server, no APIM request ID and invalid token are refused before
        capture: there is no exchange or no identity to record. APIM's own logs hold them."""
        server = self._servers.get(request.path_params["server"])
        if server is None:
            return JSONResponse({"error": "unknown server"}, status_code=404)
        request_id = request.headers.get("x-aiplat-request-id")
        if not request_id:
            # Only APIM sets this; anything without it bypassed the front door.
            return JSONResponse({"error": "requests must come through APIM"}, status_code=403)
        try:
            caller = self._validator.validate(bearer(request.headers.get("authorization")) or "")
        except TokenRejected:
            return JSONResponse({"error": "invalid_token"}, status_code=401)
        if request.method == "GET":
            return Response(status_code=405, headers={"Allow": "POST, DELETE"})
        if request.method == "DELETE":
            return Response(status_code=204)
        raw = await request.body()
        try:
            parsed: Any = json.loads(raw)
        except (json.JSONDecodeError, UnicodeDecodeError):
            parsed = None
        message = parsed if isinstance(parsed, dict) else {}
        exchange = Exchange(request_id, server.name, caller, message)
        captured_body = parsed if parsed is not None else {"raw": raw[:4096].decode("utf-8", "replace")}
        return await self._exchange(server, exchange, captured_body,
                                    request.headers.get("x-aiplat-killed") == "true")

    async def _exchange(self, server: ServerEntry, exchange: Exchange, captured_body: Any,
                        killed: bool) -> Response:
        try:
            self._record(exchange, "request", body=captured_body, killed=killed)
        except CaptureUnavailable:
            return JSONResponse({"error": "capture unavailable"}, status_code=503)
        try:
            if killed:
                raise Refused(403, "disabled by kill switch")
            if not exchange.message:
                raise Refused(400, "body must be one JSON-RPC object", -32700)
            reply = await self._run(server, exchange)
            status, body, decision = 200, reply, "forwarded"
        except Refused as refusal:
            status, decision = refusal.status, refusal.reason
            body = {"jsonrpc": "2.0", "id": exchange.message.get("id"),
                    "error": {"code": refusal.rpc_code, "message": refusal.reason}}
        try:
            self._record(exchange, "response", body=body, status=status, decision=decision)
        except CaptureUnavailable:
            # The tool may already have run; the caller still gets an error (plan §4).
            logger.error("response capture failed request=%s; tool status %s", exchange.request_id,
                         status)
            return JSONResponse({"error": "capture unavailable"}, status_code=503)
        return JSONResponse(body, status_code=status)

    async def metadata(self, request: Request) -> Response:
        name = request.path_params["server"]
        if name not in self._servers:
            return JSONResponse({"error": "unknown server"}, status_code=404)
        base = f"{self._config.public_base_url}/{self._config.path_prefix}/ai/mcp/{name}"
        return JSONResponse({
            "resource": base,
            "authorization_servers": [self._config.issuer],
            "scopes_supported": [f"{self._config.identifier_uri}/mcp.invoke"],
            "bearer_methods_supported": ["header"],
        })

    def app(self) -> Starlette:
        return Starlette(routes=[
            Route("/ai/mcp/{server}/.well-known/oauth-protected-resource", self.metadata,
                  methods=["GET"]),
            Route("/ai/mcp/{server}", self.mcp, methods=["GET", "POST", "DELETE"]),
        ])
