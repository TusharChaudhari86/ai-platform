"""End-to-end smoke run over real HTTP on 127.0.0.1. No Azure, no Docker.

    .venv/bin/python smoke.py              # exits 1 if any scenario fails

Starts the local stack on a free port in this process, then drives it like a
client would: fetch a token, call MCP tools, flip the kill switch, slow Varonis,
take Event Hubs down, replay the outbox, call the model.
"""

from __future__ import annotations

import socket
import sys
import tempfile
import threading
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Callable

import httpx
import uvicorn

from harness.apim_sim import ApimConfig
from harness.stack import LocalStack, build_stack
from run_local import create_app


@dataclass(frozen=True)
class Scenario:
    name: str
    run: Callable[["Driver"], bool]


class Driver:
    def __init__(self, base: str, stack: LocalStack) -> None:
        self.http = httpx.Client(base_url=base, timeout=5.0)
        self.stack = stack
        self._ids = iter(range(1, 10_000))

    def token(self, persona: str) -> str:
        response = self.http.post(f"/entra/{self.stack.entra.tenant_id}/oauth2/v2.0/token",
                                  data={"persona": persona})
        response.raise_for_status()
        return response.json()["access_token"]

    def state(self, **changes: object) -> None:
        self.http.post("/_local/state", json=changes).raise_for_status()

    def tool(self, persona: str, server: str, tool: str, args: dict | None = None) -> int:
        body = {"jsonrpc": "2.0", "id": next(self._ids), "method": "tools/call",
                "params": {"name": tool, "arguments": args or {}}}
        return self.http.post(self.stack.mcp_path(server), json=body,
                              headers={"Authorization": f"Bearer {self.token(persona)}"}).status_code

    def llm(self, persona: str) -> int:
        return self.http.post(self.stack.llm_path(), json={"messages": []},
                              headers={"Authorization": f"Bearer {self.token(persona)}"}).status_code

    def last_verdicts(self) -> list[str]:
        events = [e for e in self.stack.hubs.read("mcp-exchanges") if e["phase"] == "response"]
        return [v["reason"] for v in events[-1]["verdicts"]]


def _reset(d: Driver) -> None:
    d.state(kill_switch="off", kill_list="", varonis_delay=0, varonis_fail=False,
            event_hubs_down=False, outbox_down=False)


SCENARIOS: list[Scenario] = []


def scenario(name: str) -> Callable[[Callable[[Driver], bool]], Callable[[Driver], bool]]:
    def register(run: Callable[[Driver], bool]) -> Callable[[Driver], bool]:
        SCENARIOS.append(Scenario(name, run))
        return run

    return register


@scenario("no token -> 401 with resource_metadata")
def _no_token(d: Driver) -> bool:
    response = d.http.post(d.stack.mcp_path("jira"), json={})
    return response.status_code == 401 and "resource_metadata=" in response.headers.get(
        "www-authenticate", "")


@scenario("metadata is anonymous")
def _metadata(d: Driver) -> bool:
    path = f"{d.stack.mcp_path('jira')}/.well-known/oauth-protected-resource"
    return d.http.get(path).status_code == 200


@scenario("user without mcp.invoke -> 403")
def _no_scope(d: Driver) -> bool:
    return d.tool("llm-only-user", "jira", "get_ticket") == 403


@scenario("VDI user on an on-behalf-of server -> 200")
def _obo(d: Driver) -> bool:
    return d.tool("vdi-user", "jira", "get_ticket") == 200


@scenario("app on an API-key server -> 200")
def _vendor(d: Driver) -> bool:
    return d.tool("chatbot-app", "servicenow", "get_ticket") == 200


@scenario("app on an on-behalf-of server -> 403")
def _app_obo(d: Driver) -> bool:
    return d.tool("chatbot-app", "jira", "get_ticket") == 403


@scenario("user not entitled to an API-key server -> 403")
def _not_entitled(d: Driver) -> bool:
    return d.tool("power-user", "servicenow", "get_ticket") == 403


@scenario("Varonis denies arguments -> 403")
def _deny(d: Driver) -> bool:
    return d.tool("vdi-user", "jira", "get_ticket", {"q": "CONFIDENTIAL"}) == 403


@scenario("Varonis slow: read tool fails open, recorded")
def _slow_read(d: Driver) -> bool:
    d.state(varonis_delay=1)
    return (d.tool("vdi-user", "jira", "get_ticket") == 200
            and d.last_verdicts() == ["timeout_fail_open", "timeout_fail_open"])


@scenario("Varonis slow: write tool fails closed")
def _slow_write(d: Driver) -> bool:
    d.state(varonis_delay=1)
    return d.tool("vdi-user", "jira", "create_ticket") == 403


@scenario("Varonis error: even a read fails closed")
def _varonis_error(d: Driver) -> bool:
    d.state(varonis_fail=True)
    return d.tool("vdi-user", "jira", "get_ticket") == 403


@scenario("global kill switch -> 403 on MCP and LLM")
def _kill_global(d: Driver) -> bool:
    d.state(kill_switch="on")
    return d.tool("vdi-user", "jira", "get_ticket") == 403 and d.llm("vdi-user") == 403


@scenario("kill list with a server name stops only that server")
def _kill_server(d: Driver) -> bool:
    d.state(kill_list="jira")
    return (d.tool("vdi-user", "jira", "get_ticket") == 403
            and d.tool("vdi-user", "servicenow", "get_ticket") == 200)


@scenario("Event Hubs down -> outbox, then replay")
def _outbox(d: Driver) -> bool:
    d.state(event_hubs_down=True)
    served = d.tool("vdi-user", "jira", "get_ticket") == 200
    queued = len(d.stack.outbox.pending()) == 2
    d.state(event_hubs_down=False)
    return served and queued and d.http.post("/_local/outbox/replay", json={}).json()["replayed"] == 2


@scenario("Event Hubs and outbox both down -> 503")
def _no_capture(d: Driver) -> bool:
    d.state(event_hubs_down=True, outbox_down=True)
    return d.tool("vdi-user", "jira", "get_ticket") == 503


@scenario("LLM call -> 200 with APIM's identity, not the caller's token")
def _llm(d: Driver) -> bool:
    return (d.llm("vdi-user") == 200
            and d.stack.openai.received_auth[-1] == "Bearer apim-managed-identity")


@scenario("no tokens or secrets in captured files")
def _no_secrets(d: Driver) -> bool:
    files = [p for p in d.stack.hubs.root.parent.rglob("*") if p.is_file()]
    text = "".join(p.read_text() for p in files)
    return bool(files) and not any(
        s in text for s in ("local-servicenow-api-key", "obo.", "Bearer "))


def _free_port() -> int:
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


def main() -> int:
    port = _free_port()
    with tempfile.TemporaryDirectory(prefix="aiplat-smoke-") as tmp:
        stack = build_stack(Path(tmp), ApimConfig(public_base_url=f"http://127.0.0.1:{port}"))
        server = uvicorn.Server(uvicorn.Config(create_app(stack), host="127.0.0.1", port=port,
                                               log_level="warning"))
        thread = threading.Thread(target=server.run, daemon=True)
        thread.start()
        while not server.started:
            time.sleep(0.05)
        driver = Driver(f"http://127.0.0.1:{port}", stack)
        failures = 0
        for scenario in SCENARIOS:
            _reset(driver)
            try:
                ok = bool(scenario.run(driver))
            except httpx.HTTPError as exc:
                ok = False
                print(f"       {type(exc).__name__}: {exc}")
            failures += not ok
            print(f"{'PASS' if ok else 'FAIL'}  {scenario.name}")
        server.should_exit = True
        thread.join(timeout=5)
    print(f"\n{len(SCENARIOS) - failures}/{len(SCENARIOS)} scenarios passed")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
