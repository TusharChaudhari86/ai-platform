"""JSON-RPC handling, legacy (initialize) and modern (2026-07-28 per-request _meta)."""

from __future__ import annotations

import base64
import json

import pytest

from auth import Principal
from mcp_protocol import (HEADER_MISMATCH, LEGACY_VERSIONS, METHOD_NOT_FOUND, UNSUPPORTED_VERSION,
                          handle_message)

PRINCIPAL = Principal(oid="oid-1", tid="tid-1", client_id="client-1", scopes=("mcp.invoke",),
                      roles=(), token_version="2.0", audience="aud-1", kind="delegated")
MODERN = "2026-07-28"


def rpc(method, params=None, rpc_id=1):
    message = {"jsonrpc": "2.0", "method": method, "params": params or {}}
    if rpc_id is not None:
        message["id"] = rpc_id
    return message


def modern(method, params=None):
    meta = {"io.modelcontextprotocol/protocolVersion": MODERN,
            "io.modelcontextprotocol/clientInfo": {"name": "t", "version": "1"},
            "io.modelcontextprotocol/clientCapabilities": {}}
    return rpc(method, {**(params or {}), "_meta": meta})


def modern_headers(method, name=None):
    headers = {"MCP-Protocol-Version": MODERN, "Mcp-Method": method}
    if name is not None:
        headers["Mcp-Name"] = name
    return headers


def call(message, headers=None):
    return handle_message(message, headers or {}, PRINCIPAL, "stub")


@pytest.mark.parametrize("version", LEGACY_VERSIONS)
def test_initialize_echoes_supported_version(version):
    outcome = call(rpc("initialize", {"protocolVersion": version, "capabilities": {},
                                      "clientInfo": {"name": "c", "version": "1"}}))
    assert outcome.status == 200
    result = outcome.body["result"]
    assert result["protocolVersion"] == version
    assert "tools" in result["capabilities"]
    assert result["serverInfo"]["name"] == "aiplat-m0-stub-stub"


def test_initialize_unknown_version_answers_latest_legacy():
    outcome = call(rpc("initialize", {"protocolVersion": "1999-01-01"}))
    assert outcome.body["result"]["protocolVersion"] == LEGACY_VERSIONS[0]


def test_initialized_notification_is_202():
    outcome = call(rpc("notifications/initialized", rpc_id=None))
    assert outcome.status == 202
    assert outcome.body is None


def test_tools_list_has_only_whoami():
    tools = call(rpc("tools/list")).body["result"]["tools"]
    assert [tool["name"] for tool in tools] == ["whoami"]


def test_whoami_returns_claims_not_token():
    outcome = call(rpc("tools/call", {"name": "whoami", "arguments": {}}))
    result = outcome.body["result"]
    assert result["isError"] is False
    assert result["structuredContent"]["oid"] == "oid-1"
    assert result["structuredContent"]["server"] == "stub"
    assert json.loads(result["content"][0]["text"])["scp"] == ["mcp.invoke"]
    assert "resultType" not in result


def test_unknown_tool_is_invalid_params():
    outcome = call(rpc("tools/call", {"name": "nope"}))
    assert outcome.body["error"]["code"] == -32602


def test_unknown_method_legacy_is_200_with_error():
    outcome = call(rpc("resources/list"))
    assert outcome.status == 200
    assert outcome.body["error"]["code"] == METHOD_NOT_FOUND


def test_ping():
    assert call(rpc("ping")).body["result"] == {}


@pytest.mark.parametrize("message", [[], "x", {"jsonrpc": "1.0", "method": "ping", "id": 1},
                                     {"jsonrpc": "2.0", "id": 1}])
def test_invalid_messages_rejected(message):
    outcome = call(message)
    assert outcome.status == 400
    assert outcome.body["error"]["code"] == -32600


def test_legacy_unsupported_header_version_rejected():
    outcome = call(rpc("tools/list"), {"MCP-Protocol-Version": "2024-01-01"})
    assert outcome.status == 400


def test_modern_discover():
    outcome = call(modern("server/discover"), modern_headers("server/discover"))
    result = outcome.body["result"]
    assert result["resultType"] == "complete"
    assert MODERN in result["supportedVersions"]


def test_modern_tools_call_with_headers():
    outcome = call(modern("tools/call", {"name": "whoami"}), modern_headers("tools/call", "whoami"))
    assert outcome.status == 200
    assert outcome.body["result"]["resultType"] == "complete"


def test_modern_base64_name_header_decoded():
    encoded = "=?base64?" + base64.b64encode(b"whoami").decode() + "?="
    outcome = call(modern("tools/call", {"name": "whoami"}), modern_headers("tools/call", encoded))
    assert outcome.status == 200


def test_modern_missing_method_header_rejected():
    outcome = call(modern("tools/list"), {"MCP-Protocol-Version": MODERN})
    assert outcome.status == 400
    assert outcome.body["error"]["code"] == HEADER_MISMATCH


def test_modern_name_mismatch_rejected():
    outcome = call(modern("tools/call", {"name": "whoami"}), modern_headers("tools/call", "other"))
    assert outcome.body["error"]["code"] == HEADER_MISMATCH


def test_modern_unsupported_version():
    message = modern("tools/list")
    message["params"]["_meta"]["io.modelcontextprotocol/protocolVersion"] = "2099-01-01"
    outcome = call(message, {"MCP-Protocol-Version": "2099-01-01", "Mcp-Method": "tools/list"})
    assert outcome.status == 400
    assert outcome.body["error"]["code"] == UNSUPPORTED_VERSION
    assert MODERN in outcome.body["error"]["data"]["supported"]


def test_modern_unknown_method_is_404():
    outcome = call(modern("resources/list"), modern_headers("resources/list"))
    assert outcome.status == 404
    assert outcome.body["error"]["code"] == METHOD_NOT_FOUND
