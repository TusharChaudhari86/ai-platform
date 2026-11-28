"""Serve the local stack on one port for manual testing with curl or an MCP client.

    .venv/bin/python run_local.py            # http://127.0.0.1:8080

Routes:
  /dev/ai/mcp/{servicenow|jira}                  APIM -> mcp-gateway
  /dev/ai/llm/deployments/{d}/chat/completions   APIM -> model stub
  /entra/<tenant>/oauth2/v2.0/token              form persona=<name> -> access token
  /entra/<tenant>/discovery/v2.0/keys            JWKS
  /_local/state  GET   current kill switch, Varonis and Event Hubs settings
  /_local/state  POST  JSON with any of kill_switch, kill_list, varonis_delay,
                       varonis_fail, event_hubs_down, outbox_down
  /_local/outbox/replay  POST  drain the outbox into the event files
Bound to 127.0.0.1 only. Events land in .data/ (git-ignored).
"""

from __future__ import annotations

import logging
import os
from pathlib import Path

import uvicorn
from starlette.applications import Starlette
from starlette.requests import Request
from starlette.responses import JSONResponse
from starlette.routing import Mount, Route

from harness.apim_sim import ApimConfig
from harness.mock_entra import PERSONAS
from harness.stack import LocalStack, build_stack

HOST = "127.0.0.1"
PORT = int(os.environ.get("PORT", "8080"))
DATA_DIR = Path(__file__).parent / ".data"

BOOL_FIELDS = {"varonis_fail", "event_hubs_down", "outbox_down"}
STR_FIELDS = {"kill_switch", "kill_list"}


def _state(stack: LocalStack) -> dict[str, object]:
    return {
        "kill_switch": stack.named_values.kill_switch,
        "kill_list": stack.named_values.kill_list,
        "varonis_delay": stack.varonis.delay_seconds,
        "varonis_fail": stack.varonis.fail,
        "event_hubs_down": stack.hubs.down,
        "outbox_down": stack.outbox.down,
        "outbox_pending": len(stack.outbox.pending()),
        "personas": sorted(PERSONAS),
    }


def _validate(changes: object) -> dict[str, object]:
    if not isinstance(changes, dict):
        raise ValueError("body must be a JSON object")
    unknown = set(changes) - STR_FIELDS - BOOL_FIELDS - {"varonis_delay"}
    if unknown:
        raise ValueError(f"unknown fields: {sorted(unknown)}")
    for name, value in changes.items():
        ok = (isinstance(value, bool) if name in BOOL_FIELDS
              else isinstance(value, str) if name in STR_FIELDS
              else isinstance(value, (int, float)) and not isinstance(value, bool) and value >= 0)
        if not ok:
            raise ValueError(f"{name} has the wrong type")
    return changes


def _apply(stack: LocalStack, changes: dict[str, object]) -> None:
    if "kill_switch" in changes:
        stack.named_values.kill_switch = str(changes["kill_switch"])
    if "kill_list" in changes:
        stack.named_values.kill_list = str(changes["kill_list"])
    if "varonis_delay" in changes:
        stack.varonis.delay_seconds = float(changes["varonis_delay"])  # type: ignore[arg-type]
    for name, target, attr in (("varonis_fail", stack.varonis, "fail"),
                               ("event_hubs_down", stack.hubs, "down"),
                               ("outbox_down", stack.outbox, "down")):
        if name in changes:
            setattr(target, attr, bool(changes[name]))


def create_app(stack: LocalStack) -> Starlette:
    async def state(request: Request) -> JSONResponse:
        if request.method == "POST":
            # JSON only: a form post from a browser page cannot flip the switches.
            if request.headers.get("content-type", "").split(";")[0] != "application/json":
                return JSONResponse({"error": "use Content-Type: application/json"},
                                    status_code=415)
            try:
                _apply(stack, _validate(await request.json()))
            except ValueError as exc:
                return JSONResponse({"error": str(exc)}, status_code=400)
        return JSONResponse(_state(stack))

    async def replay(request: Request) -> JSONResponse:
        if request.headers.get("content-type", "").split(";")[0] != "application/json":
            return JSONResponse({"error": "use Content-Type: application/json"}, status_code=415)
        return JSONResponse({"replayed": stack.outbox.replay(stack.hubs)})

    return Starlette(routes=[
        Route("/_local/state", state, methods=["GET", "POST"]),
        Route("/_local/outbox/replay", replay, methods=["POST"]),
        Mount("/entra", app=stack.entra.app()),
        Mount("/", app=stack.app),
    ])


def main() -> None:
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s %(message)s")
    stack = build_stack(DATA_DIR, ApimConfig(public_base_url=f"http://{HOST}:{PORT}"))
    logging.getLogger("local").info("tenant %s, events in %s", stack.entra.tenant_id, DATA_DIR)
    uvicorn.run(create_app(stack), host=HOST, port=PORT, access_log=True)


if __name__ == "__main__":
    main()
