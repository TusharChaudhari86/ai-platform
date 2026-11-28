"""Stand-ins for systems outside the platform: an upstream MCP server,
Varonis Atlas and Azure OpenAI. Each records what it received so tests can
check what the platform sent (for example, which credential).
"""

from __future__ import annotations

import asyncio
import json
from dataclasses import dataclass, field
from typing import Any

from starlette.applications import Starlette
from starlette.requests import Request
from starlette.responses import JSONResponse, Response
from starlette.routing import Route

TICKET_TOOLS = (
    {"name": "get_ticket", "inputSchema": {"type": "object"}, "annotations": {"readOnlyHint": True}},
    {"name": "create_ticket", "inputSchema": {"type": "object"}},
    {"name": "bulk_export", "inputSchema": {"type": "object"}},
)


@dataclass
class UpstreamMcpStub:
    """Minimal JSON-RPC MCP server. `tools/call` echoes its arguments."""

    name: str
    received_auth: list[str] = field(default_factory=list)
    calls: list[dict[str, Any]] = field(default_factory=list)
    result_text: str | None = None

    def app(self) -> Starlette:
        async def endpoint(request: Request) -> Response:
            self.received_auth.append(request.headers.get("authorization", ""))
            message = json.loads(await request.body())
            self.calls.append(message)
            method, rpc_id = message.get("method"), message.get("id")
            if method == "initialize":
                result: dict[str, Any] = {
                    "protocolVersion": "2025-11-25",
                    "capabilities": {"tools": {}},
                    "serverInfo": {"name": f"stub-{self.name}", "version": "0.1.0"},
                }
            elif method == "tools/list":
                result = {"tools": list(TICKET_TOOLS)}
            elif method == "tools/call":
                params = message.get("params", {})
                text = self.result_text or json.dumps(
                    {"tool": params.get("name"), "arguments": params.get("arguments", {})}
                )
                result = {"content": [{"type": "text", "text": text}], "isError": False}
            else:
                return JSONResponse({"jsonrpc": "2.0", "id": rpc_id,
                                     "error": {"code": -32601, "message": "Method not found"}})
            return JSONResponse({"jsonrpc": "2.0", "id": rpc_id, "result": result})

        return Starlette(routes=[Route("/mcp", endpoint, methods=["POST"])])


@dataclass
class VaronisStub:
    """Policy decision point. Denies payloads containing a marker; can be slow or broken."""

    deny_marker: str = "CONFIDENTIAL"
    delay_seconds: float = 0.0
    fail: bool = False
    checks: list[dict[str, Any]] = field(default_factory=list)

    def app(self) -> Starlette:
        async def check(request: Request) -> Response:
            body = await request.json()
            self.checks.append(body)
            if self.delay_seconds:
                await asyncio.sleep(self.delay_seconds)
            if self.fail:
                return JSONResponse({"error": "internal"}, status_code=500)
            denied = self.deny_marker in json.dumps(body.get("payload"))
            return JSONResponse({"verdict": "deny" if denied else "allow"})

        return Starlette(routes=[Route("/v1/check", check, methods=["POST"])])


@dataclass
class OpenAiStub:
    """Chat completions endpoint that reports a fixed token usage."""

    total_tokens: int = 500
    received_auth: list[str] = field(default_factory=list)

    def app(self) -> Starlette:
        async def chat(request: Request) -> Response:
            self.received_auth.append(request.headers.get("authorization", ""))
            await request.body()
            prompt = self.total_tokens // 2
            return JSONResponse({
                "id": "chatcmpl-local",
                "object": "chat.completion",
                "choices": [{"index": 0, "message": {"role": "assistant", "content": "ok"},
                             "finish_reason": "stop"}],
                "usage": {"prompt_tokens": prompt, "completion_tokens": self.total_tokens - prompt,
                          "total_tokens": self.total_tokens},
            })

        return Starlette(routes=[
            Route("/openai/deployments/{deployment}/chat/completions", chat, methods=["POST"]),
        ])
