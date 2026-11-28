"""Minimal MCP JSON-RPC handling for the stub: one tool, `whoami`.

Dual-era per the 2026-07-28 versioning page: answers legacy `initialize`
clients (2025-03-26 .. 2025-11-25) and modern per-request `_meta` clients
(2026-07-28). Pure functions: no I/O, no token access.
"""

from __future__ import annotations

import base64
import json
from dataclasses import dataclass
from typing import Any, Mapping

from auth import Principal

LEGACY_VERSIONS = ("2025-11-25", "2025-06-18", "2025-03-26")
MODERN_VERSIONS = ("2026-07-28",)
META_VERSION_KEY = "io.modelcontextprotocol/protocolVersion"
SERVER_VERSION = "0.1.0"

PARSE_ERROR = -32700
INVALID_REQUEST = -32600
METHOD_NOT_FOUND = -32601
INVALID_PARAMS = -32602
HEADER_MISMATCH = -32020
UNSUPPORTED_VERSION = -32022

WHOAMI_TOOL = {
    "name": "whoami",
    "title": "Who am I",
    "description": "Returns the non-sensitive identity claims the platform saw on this call.",
    "inputSchema": {"type": "object", "additionalProperties": False},
    "annotations": {"readOnlyHint": True},
}


@dataclass(frozen=True)
class RpcOutcome:
    status: int
    body: dict[str, Any] | None
    rpc_method: str | None = None


def _error(status: int, rpc_id: Any, code: int, message: str, data: Any = None,
           method: str | None = None) -> RpcOutcome:
    error: dict[str, Any] = {"code": code, "message": message}
    if data is not None:
        error["data"] = data
    return RpcOutcome(status, {"jsonrpc": "2.0", "id": rpc_id, "error": error}, method)


def _ok(rpc_id: Any, result: dict[str, Any], method: str, modern: bool) -> RpcOutcome:
    body_result = {"resultType": "complete", **result} if modern else result
    return RpcOutcome(200, {"jsonrpc": "2.0", "id": rpc_id, "result": body_result}, method)


def parse_error() -> RpcOutcome:
    return _error(400, None, PARSE_ERROR, "Parse error")


def _lower_keys(headers: Mapping[str, str]) -> dict[str, str]:
    return {key.lower(): value for key, value in headers.items()}


def _decode_header_value(value: str) -> str | None:
    if value.startswith("=?base64?") and value.endswith("?="):
        try:
            return base64.b64decode(value[len("=?base64?"):-2], validate=True).decode("utf-8")
        except ValueError:
            return None
    return value


def _server_info(server: str) -> dict[str, str]:
    return {"name": f"aiplat-m0-stub-{server}", "version": SERVER_VERSION}


def _initialize(rpc_id: Any, params: dict[str, Any], server: str) -> RpcOutcome:
    requested = params.get("protocolVersion")
    version = requested if requested in LEGACY_VERSIONS else LEGACY_VERSIONS[0]
    result = {
        "protocolVersion": version,
        "capabilities": {"tools": {"listChanged": False}},
        "serverInfo": _server_info(server),
        "instructions": "M0 sign-in spike stub. Call whoami to see the identity the server received.",
    }
    return _ok(rpc_id, result, "initialize", modern=False)


def _discover(rpc_id: Any, server: str) -> RpcOutcome:
    result = {
        "supportedVersions": list(MODERN_VERSIONS + LEGACY_VERSIONS),
        "capabilities": {"tools": {"listChanged": False}},
        "_meta": {"io.modelcontextprotocol/serverInfo": _server_info(server)},
    }
    return _ok(rpc_id, result, "server/discover", modern=True)


def _call_tool(rpc_id: Any, params: dict[str, Any], principal: Principal,
               server: str, modern: bool) -> RpcOutcome:
    name = params.get("name")
    if name != WHOAMI_TOOL["name"]:
        return _error(200, rpc_id, INVALID_PARAMS, f"Unknown tool: {name}", method="tools/call")
    claims = {**principal.as_dict(), "server": server}
    result = {
        "content": [{"type": "text", "text": json.dumps(claims, indent=2)}],
        "structuredContent": claims,
        "isError": False,
    }
    return _ok(rpc_id, result, "tools/call", modern)


def _dispatch(method: str, rpc_id: Any, params: dict[str, Any], principal: Principal,
              server: str, modern: bool) -> RpcOutcome:
    if method == "initialize" and not modern:
        return _initialize(rpc_id, params, server)
    if method == "server/discover":
        return _discover(rpc_id, server)
    if method == "ping":
        return _ok(rpc_id, {}, method, modern)
    if method == "tools/list":
        return _ok(rpc_id, {"tools": [WHOAMI_TOOL]}, method, modern)
    if method == "tools/call":
        return _call_tool(rpc_id, params, principal, server, modern)
    status = 404 if modern else 200
    return _error(status, rpc_id, METHOD_NOT_FOUND, f"Method not found: {method}", method=method)


def _check_modern_headers(message: dict[str, Any], version: str,
                          headers: dict[str, str]) -> RpcOutcome | None:
    rpc_id, method = message.get("id"), message["method"]
    if headers.get("mcp-protocol-version") != version:
        return _error(400, rpc_id, HEADER_MISMATCH,
                      "Header mismatch: MCP-Protocol-Version missing or differs from _meta", method=method)
    if version not in MODERN_VERSIONS:
        return _error(400, rpc_id, UNSUPPORTED_VERSION, "Unsupported protocol version",
                      {"supported": list(MODERN_VERSIONS + LEGACY_VERSIONS), "requested": version},
                      method=method)
    if headers.get("mcp-method") != method:
        return _error(400, rpc_id, HEADER_MISMATCH,
                      "Header mismatch: Mcp-Method missing or differs from body", method=method)
    if method == "tools/call":
        name = _decode_header_value(headers.get("mcp-name", ""))
        if name != message.get("params", {}).get("name"):
            return _error(400, rpc_id, HEADER_MISMATCH,
                          "Header mismatch: Mcp-Name missing or differs from body", method=method)
    return None


def _check_legacy_headers(message: dict[str, Any], headers: dict[str, str]) -> RpcOutcome | None:
    version = headers.get("mcp-protocol-version")
    if version is None or version in LEGACY_VERSIONS or message["method"] == "initialize":
        return None
    return _error(400, message.get("id"), INVALID_REQUEST,
                  f"Unsupported MCP-Protocol-Version: {version}", method=message["method"])


def _is_valid_message(message: Any) -> bool:
    return (
        isinstance(message, dict)
        and message.get("jsonrpc") == "2.0"
        and isinstance(message.get("method"), str)
        and isinstance(message.get("params", {}), dict)
    )


def handle_message(message: Any, headers: Mapping[str, str], principal: Principal,
                   server: str) -> RpcOutcome:
    """Handle one JSON-RPC message posted to /ai/mcp/<server>."""
    if not _is_valid_message(message):
        return _error(400, None, INVALID_REQUEST, "Invalid Request: expected one JSON-RPC 2.0 message")
    method = message["method"]
    if "id" not in message:
        return RpcOutcome(202, None, method)
    params = message.get("params", {})
    lowered = _lower_keys(headers)
    meta = params.get("_meta")
    meta_version = meta.get(META_VERSION_KEY) if isinstance(meta, dict) else None
    modern = meta_version is not None and method != "initialize"
    problem = (_check_modern_headers(message, meta_version, lowered) if modern
               else _check_legacy_headers(message, lowered))
    if problem is not None:
        return problem
    return _dispatch(method, message["id"], params, principal, server, modern)
