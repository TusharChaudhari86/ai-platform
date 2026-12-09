#!/usr/bin/env python3
"""End-to-end test of the usage, authentication, authorization and evidence logs (logging plan, section 10).

Drives real calls through APIM as the onboarded background app `sample-app`
(its client secret is added by hand to Key Vault as `sample-app-client-secret`),
then waits for the rows in the zone workspace and checks each one through the
KQL functions dashboards use. Stdlib only; Azure CLI for everything else.

Scenarios: allowed LLM call with tokens; no token; malformed token; token for
another audience; model the app has no role for; MCP tools/list and a read
tool through mcp-gateway (evidence complete); a secret in tool arguments
(refused by gateway policy); the echo stand-in (edge only); the APIM rate
limit; the token limit; the global kill switch (switched on for a few seconds
and back); an access group add and remove with grant_access.py.

User (delegated) flows need an interactive sign-in and are not covered here.

Usage (from infra/):  stacks/env/gateway/test-logging.py dev [--skip-slow]
"""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

INFRA = Path(__file__).resolve().parents[3]
TF = INFRA / "tf"
GRANT = INFRA / "stacks/env/identity/grant_access.py"
# Entra IDs, groups and apps: written by the admin UI reconciler after each apply.
RECONCILED = INFRA.parent / "admin-ui" / "state"


def sample_app(env: str) -> str:
    """The test caller app; outputs.json keys apps by their Entra display name."""
    return f"aiplat-sample-app-{env}"

MCP_ACCEPT = "application/json, text/event-stream"
WAIT_MINUTES = 20


def sh(*args: str) -> str:
    return subprocess.run(args, check=True, capture_output=True, text=True).stdout.strip()


def tf_output(env: str, stack: str, name: str) -> Any:
    return json.loads(sh(str(TF), env, stack, "output", "-json", name))


def reconciled(env: str) -> dict[str, Any]:
    path = RECONCILED / env / "outputs.json"
    if not path.is_file():
        sys.exit(f"No {path}; refresh outputs in the portal (or `reconcile {env} outputs`) first.")
    return json.loads(path.read_text())


@dataclass
class Expect:
    name: str
    status: int
    checks: dict[str, Any] = field(default_factory=dict)  # column -> value, or callable(row) -> bool
    correlation: str = ""
    gateway: dict[str, Any] | None = None  # expected gateway call columns, if the call reaches mcp-gateway
    evidence_complete: bool | None = None


@dataclass
class Http:
    base: str
    results: list[Expect] = field(default_factory=list)

    def call(self, path: str, body: dict[str, Any], token: str | None, accept: str = "application/json") -> tuple[int, str, str]:
        request = urllib.request.Request(f"{self.base}/{path}", data=json.dumps(body).encode(), method="POST")
        request.add_header("Content-Type", "application/json")
        request.add_header("Accept", accept)
        if token:
            request.add_header("Authorization", f"Bearer {token}")
        try:
            with urllib.request.urlopen(request, timeout=120) as response:
                return response.status, response.headers.get("x-correlation-id", ""), response.read().decode(errors="replace")
        except urllib.error.HTTPError as error:
            return error.code, error.headers.get("x-correlation-id", ""), error.read().decode(errors="replace")

    def expect(self, expect: Expect, path: str, body: dict[str, Any], token: str | None, accept: str = "application/json") -> None:
        status, correlation, text = self.call(path, body, token, accept)
        expect.correlation = correlation
        ok = status == expect.status and bool(correlation)
        print(f"  {'ok ' if ok else 'BAD'} {expect.name}: HTTP {status} (want {expect.status}) correlation {correlation or 'missing'}")
        if not ok:
            print(f"      body: {text[:300]}")
        self.results.append(expect)


def app_token(env: str, scope: str) -> str:
    client_id = reconciled(env)["apps"][sample_app(env)]["client_id"]
    tenant = sh("az", "account", "show", "--query", "tenantId", "-o", "tsv")
    key_vault = tf_output(env, "gateway", "service")["key_vault_name"]
    secret = sh("az", "keyvault", "secret", "show", "--vault-name", key_vault, "--name", f"{sample_app(env)}-client-secret", "--query", "value", "-o", "tsv")
    form = urllib.parse.urlencode({"client_id": client_id, "client_secret": secret, "grant_type": "client_credentials", "scope": scope}).encode()
    with urllib.request.urlopen(f"https://login.microsoftonline.com/{tenant}/oauth2/v2.0/token", form, timeout=30) as response:
        return json.load(response)["access_token"]


def mcp(method: str, **params: Any) -> dict[str, Any]:
    return {"jsonrpc": "2.0", "id": 1, "method": method, **({"params": params} if params else {})}


def chat(model: str, text: str, max_tokens: int = 200) -> dict[str, Any]:
    return {"model": model, "messages": [{"role": "user", "content": text}], "max_completion_tokens": max_tokens}


def as_json(value: Any) -> dict[str, Any]:
    """Dynamic columns come back from the CLI as JSON text."""
    return json.loads(value) if isinstance(value, str) and value else (value or {})


def positive(column: str):
    return lambda row: float(row.get(column) or 0) > 0


def drive(env: str, skip_slow: bool) -> tuple[list[Expect], float]:
    started = time.time()
    http = Http(tf_output(env, "gateway", "gateway_url"))
    model = tf_output(env, "data", "openai")["deployments"][0]
    token = app_token(env, f"{reconciled(env)['platform_api']['identifier_uri']}/.default")
    other_audience = app_token(env, "https://management.azure.com/.default")

    print("1. LLM path")
    http.expect(Expect("llm allowed, tokens counted", 200, {"AuthOutcome": "success", "AuthzDecision": "allow", "AuthzRule": "app-role",
                                                            "Model": model, "UsageSource": "response", "PromptTokens": positive("PromptTokens"),
                                                            "TotalTokens": positive("TotalTokens"), "AppName": sample_app(env)},
                       gateway={"Outcome": "allow"}, evidence_complete=True),
                "ai/llm/v1/chat/completions", chat(model, "Reply with exactly: logging ok"), token)
    http.expect(Expect("llm without token", 401, {"AuthOutcome": "failure", "AuthFailureReason": "TokenNotPresent"}),
                "ai/llm/v1/chat/completions", chat(model, "x"), None)
    http.expect(Expect("llm malformed token", 401, {"AuthOutcome": "failure", "AuthFailureReason": lambda r: bool(r.get("AuthFailureReason"))}),
                "ai/llm/v1/chat/completions", chat(model, "x"), "abc.def.ghi")
    http.expect(Expect("llm token for another audience", 401, {"AuthOutcome": "failure"}),
                "ai/llm/v1/chat/completions", chat(model, "x"), other_audience)
    http.expect(Expect("llm model without a role", 403, {"AuthOutcome": "success", "AuthzDecision": "deny", "AuthzRule": "app-role", "Resource": "gpt-4o"}),
                "ai/llm/v1/chat/completions", chat("gpt-4o", "x"), token)

    print("2. MCP path")
    http.expect(Expect("mcp tools/list through the gateway", 200, {"Api": "mcp", "Server": "platform-tools", "AuthzDecision": "allow"},
                       gateway={"Outcome": "allow", "McpMethod": "tools/list"}, evidence_complete=True),
                "ai/mcp/platform-tools/mcp", mcp("tools/list"), token, MCP_ACCEPT)
    http.expect(Expect("mcp read tool", 200, {"Server": "platform-tools"},
                       gateway={"Outcome": "allow", "Tool": "whoami", "ToolClass": "read"}, evidence_complete=True),
                "ai/mcp/platform-tools/mcp", mcp("tools/call", name="whoami", arguments={}), token, MCP_ACCEPT)
    http.expect(Expect("mcp secret in arguments refused by policy", 403, {"AuthzDecision": "allow"},
                       gateway={"Outcome": "deny", "DenyStep": "policy", "PolicyFindings": lambda r: str(as_json(r.get("PolicyFindings")).get("secret")) == "1"},
                       evidence_complete=True),
                "ai/mcp/platform-tools/mcp", mcp("tools/call", name="search_runbooks", arguments={"query": "AKIAABCDEFGHIJKLMNOP"}), token, MCP_ACCEPT)
    http.expect(Expect("mcp echo stand-in (no gateway)", 200, {"Server": "echo", "AuthzDecision": "allow"}),
                "ai/mcp/echo/mcp", mcp("tools/list"), token, MCP_ACCEPT)

    if not skip_slow:
        print("3. Limits")
        rate_limited = None
        for _ in range(70):
            status, correlation, _ = http.call("ai/mcp/echo/mcp", mcp("tools/list"), token, MCP_ACCEPT)
            if status == 429:
                rate_limited = correlation
                break
        record(http, Expect("mcp rate limit", 429, {"AuthzDecision": "deny", "AuthzRule": "rate-limit"}), rate_limited)
        throttled = None
        for _ in range(8):
            status, correlation, _ = http.call("ai/llm/v1/chat/completions", chat(model, "Write 300 words about logging.", 600), token)
            if status == 429:
                throttled = correlation
                break
        record(http, Expect("llm token limit", 429, {"AuthzDecision": "deny", "AuthzRule": "token-limit"}), throttled)

        print("4. Kill switch (on for a few seconds, then off)")
        killed = kill_switch_call(http, http.base, token)
        record(http, Expect("global kill switch", 503, {"AuthzRule": "killswitch-global", "AuthOutcome": "not_evaluated"}), killed)

    print("5. Access change")
    access_change(env)
    return http.results, started


def record(http: Http, expect: Expect, correlation: str | None) -> None:
    expect.correlation = correlation or ""
    print(f"  {'ok ' if correlation else 'BAD'} {expect.name}: {'HTTP ' + str(expect.status) + ' correlation ' + correlation if correlation else 'never reached'}")
    http.results.append(expect)


def kill_switch_call(http: Http, gateway_url: str, token: str) -> str | None:
    args = ["az", "apim", "nv", "update", "-g", "rg-aiplat-dev-eus", "--service-name", gateway_url.split("//")[1].split(".")[0], "--named-value-id", "kill-switch-global", "-o", "none"]
    sh(*args, "--value", "true")
    try:
        for _ in range(30):
            status, correlation, _ = http.call("ai/mcp/echo/mcp", mcp("tools/list"), token, MCP_ACCEPT)
            if status == 503:
                return correlation
            time.sleep(2)
        return None
    finally:
        sh(*args, "--value", "false")
        print("  kill switch back off")


def access_change(env: str) -> None:
    """Add then remove you in a group you are not in; if you are in all of them, only a no-op add (never removes real access)."""
    groups = reconciled(env)["groups"]
    me = json.loads(sh("az", "ad", "signed-in-user", "show", "--query", "{id:id,upn:userPrincipalName}", "-o", "json"))
    for key, group in sorted(groups.items()):
        member = json.loads(sh("az", "ad", "group", "member", "check", "--group", group["object_id"], "--member-id", me["id"], "-o", "json"))["value"]
        if not member:
            for extra in ([], ["--remove"]):
                subprocess.run(["uv", "run", "--quiet", "--script", str(GRANT), env, me["upn"], key, "--reason", "E2E-logging-test", *extra], check=True)
            return
    key = sorted(groups)[0]
    print(f"  you are in every access group: a no-op add to {key} (logged with result no-op)")
    subprocess.run(["uv", "run", "--quiet", "--script", str(GRANT), env, me["upn"], key, "--reason", "E2E-logging-test"], check=True)


def query(workspace: str, kql: str) -> list[dict[str, Any]]:
    return json.loads(sh("az", "monitor", "log-analytics", "query", "-w", workspace, "--analytics-query", kql, "-o", "json"))


def matches(row: dict[str, Any], checks: dict[str, Any]) -> list[str]:
    bad = []
    for column, want in checks.items():
        ok = want(row) if callable(want) else str(row.get(column)) == str(want)
        if not ok:
            bad.append(f"{column}={row.get(column)!r}")
    return bad


def verify(workspace: str, results: list[Expect], started: float) -> bool:
    ids = [e.correlation for e in results if e.correlation]
    id_list = ",".join(f"'{i}'" for i in ids)
    deadline = time.time() + WAIT_MINUTES * 60
    print(f"6. Waiting for {len(ids)} edge rows (ingestion takes a few minutes)")
    edge: dict[str, dict[str, Any]] = {}
    while time.time() < deadline:
        rows = query(workspace, f"AiplatRequests() | where TimeGenerated > ago(2h) and CorrelationId in ({id_list})")
        edge = {r["CorrelationId"]: r for r in rows}
        if len(edge) == len(ids):
            break
        print(f"  {len(edge)}/{len(ids)} so far")
        time.sleep(30)
    gateway = {r["CorrelationId"]: r for r in query(workspace, f"AiplatGateway_CL | where TimeGenerated > ago(2h) and CorrelationId in ({id_list}) | summarize arg_max(TimeGenerated, *) by EventId")}
    evidence = {r["CorrelationId"]: r for r in query(workspace, f"AiplatEvidence() | where TimeGenerated > ago(2h) and CorrelationId in ({id_list})")}
    counts = {r["CorrelationId"]: int(r["n"]) for r in query(workspace, f"AiplatEdge_CL | where TimeGenerated > ago(2h) and CorrelationId in ({id_list}) | summarize n = dcount(EventId) by CorrelationId")}

    passed = True
    print("7. Rows")
    for e in results:
        problems = []
        if not e.correlation:
            problems.append("no request reached the expected status")
        elif e.correlation not in edge:
            problems.append("no edge row")
        else:
            row = edge[e.correlation]
            problems += matches(row, {"Status": e.status, **e.checks})
            if counts.get(e.correlation) != 1:
                problems.append(f"{counts.get(e.correlation)} edge events, want exactly 1")
            text = json.dumps(row)
            if "Bearer" in text or "eyJ" in text:
                problems.append("a token leaked into the row")
            if e.gateway is not None:
                g = gateway.get(e.correlation)
                problems += ["no gateway row"] if g is None else [f"gateway {p}" for p in matches(g, e.gateway)]
            if e.evidence_complete is not None:
                ev = evidence.get(e.correlation)
                if ev is None or bool(ev.get("Complete")) != e.evidence_complete:
                    problems.append(f"evidence Complete={None if ev is None else ev.get('Complete')}")
        passed &= not problems
        print(f"  {'PASS' if not problems else 'FAIL'} {e.name}" + ("" if not problems else ": " + "; ".join(problems)))

    changes = query(workspace, "AiplatAccessChanges() | where TimeGenerated > ago(2h) and Reason == 'E2E-logging-test' | project Action, Target, Result")
    deadline = time.time() + 10 * 60
    while not changes and time.time() < deadline:
        time.sleep(30)
        changes = query(workspace, "AiplatAccessChanges() | where TimeGenerated > ago(2h) and Reason == 'E2E-logging-test' | project Action, Target, Result")
    print(f"  {'PASS' if changes else 'FAIL'} access changes logged: {[(c['Action'], c['Target'], c['Result']) for c in changes]}")
    passed &= bool(changes)
    leak = query(workspace, "union AiplatEdge_CL, AiplatGateway_CL, AiplatEvidence_CL | where TimeGenerated > ago(2h) | where tostring(pack_all()) has 'AKIAABCDEFGHIJKLMNOP' or tostring(pack_all()) has 'logging ok' | count")
    no_leak = int(leak[0]["Count"]) == 0
    print(f"  {'PASS' if no_leak else 'FAIL'} no prompt, answer or secret text in any table")
    health = query(workspace, "AiplatPipelineHealth() | where TimeGenerated > ago(30m) | summarize Read = sum(Read), Quarantined = sum(Quarantined), MaxLag = max(MaxLagSeconds)")
    print(f"  info pipeline health (30 min): {health[0] if health else 'no rows yet'}")
    return passed and no_leak


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("env")
    parser.add_argument("--skip-slow", action="store_true", help="skip rate limit, token limit and kill switch")
    args = parser.parse_args()
    workspace = sh("az", "monitor", "log-analytics", "workspace", "show", "-g", "rg-aiplat-shared-nonprod-eus", "-n", "log-aiplat-nonprod-eus", "--query", "customerId", "-o", "tsv")
    sys.stdout.reconfigure(line_buffering=True)
    results, started = drive(args.env, args.skip_slow)
    ok = verify(workspace, results, started)
    print("RESULT:", "PASS" if ok else "FAIL")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
