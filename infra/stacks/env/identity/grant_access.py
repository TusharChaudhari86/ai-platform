#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.11"
# dependencies = ["azure-identity>=1.17"]
# ///
"""Grant or revoke a user's platform access by adding or removing them from
an access group (RES), as the access request process (SailPoint) does after an
approval. Stand-in for that process in DEV.

The groups and what each grants (models, MCP servers, SSO apps) come from the
local admin UI's reconciler (admin-ui/state/<env>/outputs.json). Terraform no
longer manages any Entra object; the identity stack keeps only this script.

Usage (from infra/):
    stacks/env/identity/grant_access.py dev jdoe@contoso.com LLM,MCP
    stacks/env/identity/grant_access.py dev jdoe@contoso.com SSO --remove
    stacks/env/identity/grant_access.py              # asks for each value

Signs in with your Azure CLI login (DefaultAzureCredential); you must own the
groups (operators do) or hold a directory role that may change membership.

Every add and remove is also sent as an access-change event
(`com.aiplat.access.change.v1`, logging plan L7) to the environment's LLM audit
hub, with your object ID and --reason (for example a ticket ID). An event that
cannot be sent is kept in a spool file next to this script and sent on the
next run; the membership change itself is never undone.
"""

from __future__ import annotations

import argparse
import base64
import json
import re
import subprocess
import sys
import uuid
from datetime import UTC, datetime
import urllib.error
import urllib.parse
import urllib.request
from collections.abc import Callable
from pathlib import Path
from typing import Any

GRAPH = "https://graph.microsoft.com/v1.0"
TF = Path(__file__).resolve().parents[3] / "tf"
SPOOL = Path(__file__).resolve().parent / ".access-events.spool"
# The admin UI reconciler writes <env>/outputs.json here after each apply.
STATE_DIR = Path(__file__).resolve().parents[4] / "admin-ui" / "state"
EVENT_TYPE = "com.aiplat.access.change.v1"
USER_PATTERN = re.compile(r"^[A-Za-z0-9._%+#-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$")
ALREADY_MEMBER = "added object references already exist"

# method, path (below /v1.0), JSON body -> status, JSON response
GraphCall = Callable[[str, str, "dict[str, Any] | None"], "tuple[int, dict[str, Any]]"]


class AccessError(Exception):
    """A request that cannot be carried out; the message is shown to the operator."""


# --- Input ------------------------------------------------------------------------


def validate_user(user: str) -> str:
    """Accept a sign-in name or email address; refuse anything that could break the Graph filter."""
    user = user.strip()
    if not USER_PATTERN.match(user):
        raise AccessError(f"'{user}' is not an email address or sign-in name.")
    return user


def parse_access(text: str, groups: dict[str, Any]) -> list[str]:
    """Turn 'llm, MCP' into ['LLM', 'MCP'], refusing keys that are not access groups."""
    keys = [k.strip().upper() for k in text.split(",") if k.strip()]
    if not keys:
        raise AccessError(f"Give at least one access. Choose from: {', '.join(sorted(groups))}.")
    unknown = [k for k in keys if k not in groups]
    if unknown:
        raise AccessError(f"Unknown access '{unknown[0]}'. Choose from: {', '.join(sorted(groups))}.")
    return list(dict.fromkeys(keys))


def describe(group: dict[str, Any]) -> str:
    """What a group grants, for example 'LLM models: gpt-5-mini'."""
    parts = [
        ("LLM models", group.get("llm_models") or []),
        ("MCP servers", group.get("mcp_servers") or []),
        ("SSO apps", group.get("sso_apps") or []),
    ]
    return "; ".join(f"{label}: {', '.join(items)}" for label, items in parts if items)


# --- Graph ------------------------------------------------------------------------


def user_filter(user: str) -> str:
    """Graph filter matching a member's sign-in name, a guest's email or other emails."""
    return f"userPrincipalName eq '{user}' or mail eq '{user}' or otherMails/any(m:m eq '{user}')"


def graph_error(status: int, body: dict[str, Any]) -> str:
    return f"HTTP {status}: {body.get('error', {}).get('message', 'no details')}"


def find_user(graph: GraphCall, user: str) -> dict[str, Any]:
    query = urllib.parse.urlencode({"$filter": user_filter(user), "$select": "id,displayName,userPrincipalName", "$count": "true"})
    status, body = graph("GET", f"/users?{query}", None)
    if status != 200:
        raise AccessError(f"Looking up {user} failed: {graph_error(status, body)}")
    found = body.get("value", [])
    if not found:
        raise AccessError(f"No user {user} in this tenant. Guests must be invited first.")
    if len(found) > 1:
        raise AccessError(f"{len(found)} users match {user}; give the exact sign-in name.")
    return found[0]


def add_member(graph: GraphCall, group_id: str, user_id: str) -> str:
    status, body = graph("POST", f"/groups/{group_id}/members/$ref", {"@odata.id": f"{GRAPH}/directoryObjects/{user_id}"})
    if status == 204:
        return "added"
    if status == 400 and ALREADY_MEMBER in body.get("error", {}).get("message", ""):
        return "already a member"
    raise AccessError(f"Adding to group {group_id} failed: {graph_error(status, body)}")


def remove_member(graph: GraphCall, group_id: str, user_id: str) -> str:
    status, body = graph("DELETE", f"/groups/{group_id}/members/{user_id}/$ref", None)
    if status == 204:
        return "removed"
    if status == 404:
        return "not a member"
    raise AccessError(f"Removing from group {group_id} failed: {graph_error(status, body)}")


def make_graph(token: str) -> GraphCall:
    """A Graph caller with the operator's token; returns status and JSON body, never raises on HTTP errors."""

    def call(method: str, path: str, body: dict[str, Any] | None = None) -> tuple[int, dict[str, Any]]:
        data = json.dumps(body).encode() if body is not None else None
        request = urllib.request.Request(f"{GRAPH}{path}", data=data, method=method)
        request.add_header("Authorization", f"Bearer {token}")
        request.add_header("ConsistencyLevel", "eventual")
        if data is not None:
            request.add_header("Content-Type", "application/json")
        try:
            with urllib.request.urlopen(request, timeout=30) as response:
                raw = response.read()
                return response.status, json.loads(raw) if raw else {}
        except urllib.error.HTTPError as error:
            raw = error.read()
            try:
                return error.code, json.loads(raw) if raw else {}
            except json.JSONDecodeError:
                return error.code, {"error": {"message": raw.decode(errors="replace")[:200]}}

    return call


# --- Access-change events (logging plan L7) -------------------------------------

RESULTS = {"added": ("add", "success"), "removed": ("remove", "success"),
           "already a member": ("add", "no-op"), "not a member": ("remove", "no-op")}


def access_event(env: str, outcome: str, group: dict[str, Any], person: dict[str, Any], operator_oid: str, reason: str) -> dict[str, Any]:
    """One CloudEvent per membership change, without anything but IDs, names and the reason."""
    action, result = RESULTS[outcome]
    return {
        "specversion": "1.0",
        "id": str(uuid.uuid4()),
        "source": f"/aiplat/{env}/grant-access",
        "type": EVENT_TYPE,
        "time": datetime.now(UTC).isoformat(timespec="milliseconds").replace("+00:00", "Z"),
        "correlationid": str(uuid.uuid4()),
        "environment": env,
        "datacontenttype": "application/json",
        "data": {
            "action": action, "group_name": group["display_name"], "group_id": group["object_id"],
            "member_oid": person["id"], "member_upn": person.get("userPrincipalName", ""),
            "operator_oid": operator_oid, "reason": reason, "result": result,
        },
    }


Sender = Callable[[dict[str, Any]], None]


def send_or_spool(events: list[dict[str, Any]], send: Sender, spool: Path = SPOOL) -> int:
    """Send spooled events first, then these; whatever fails stays in the spool. Returns how many were sent."""
    pending = [json.loads(line) for line in spool.read_text().splitlines() if line.strip()] if spool.exists() else []
    left: list[dict[str, Any]] = []
    sent = 0
    for event in [*pending, *events]:
        if left:
            left.append(event)
            continue
        try:
            send(event)
            sent += 1
        except Exception as error:  # noqa: BLE001 - any failure keeps the event for the next run
            print(f"Warning: access-change event not sent ({type(error).__name__}); kept in {spool.name}.", file=sys.stderr)
            left.append(event)
    if left:
        spool.write_text("".join(json.dumps(e) + "\n" for e in left))
        spool.chmod(0o600)
    elif spool.exists():
        spool.unlink()
    return sent


def make_sender(namespace: str, hub: str, token: str) -> Sender:
    """Event Hubs REST send with the operator's Entra token (Azure Event Hubs Data Sender on the hub)."""

    def send(event: dict[str, Any]) -> None:
        request = urllib.request.Request(f"https://{namespace}/{hub}/messages", data=json.dumps(event).encode(), method="POST")
        request.add_header("Authorization", f"Bearer {token}")
        request.add_header("Content-Type", "application/atom+xml;type=entry;charset=utf-8")
        with urllib.request.urlopen(request, timeout=30) as response:
            if response.status not in (200, 201):
                raise AccessError(f"Event Hubs answered HTTP {response.status}")

    return send


def token_oid(token: str) -> str:
    payload = token.split(".")[1]
    payload += "=" * (-len(payload) % 4)
    return str(json.loads(base64.urlsafe_b64decode(payload)).get("oid", ""))


# --- Wiring -----------------------------------------------------------------------


def load_groups(env: str, state_dir: Path = STATE_DIR) -> dict[str, Any]:
    """Access groups from the admin UI reconciler's outputs file (names never hard-coded here)."""
    path = state_dir / env / "outputs.json"
    if not path.is_file():
        raise AccessError(f"No {path}; run Plan and Apply in the local admin UI (ai-platform/admin-ui) for {env} first.")
    groups: dict[str, Any] = json.loads(path.read_text()).get("groups") or {}
    if not groups:
        raise AccessError(f"No access groups in {env}; add them in the admin UI (admin-ui/config/{env}/access.yaml) and apply.")
    return groups


def load_audit_hub(env: str) -> tuple[str, str]:
    """The LLM audit hub, where access-change events go, from the gateway stack's output."""
    result = subprocess.run([str(TF), env, "gateway", "output", "-json", "service"], check=False, capture_output=True, text=True)
    if result.returncode != 0:
        raise AccessError(f"Could not read the gateway stack's service output for {env}: {result.stderr.strip()[-300:]}")
    service = json.loads(result.stdout)
    return service["event_hubs_namespace"], service["llm_hub"]


def token_for(scope: str) -> str:
    from azure.identity import DefaultAzureCredential

    return DefaultAzureCredential(exclude_interactive_browser_credential=True).get_token(scope).token


def graph_token() -> str:
    return token_for("https://graph.microsoft.com/.default")


def ask(value: str | None, prompt: str) -> str:
    return value if value else input(f"{prompt}: ").strip()


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Add a user to, or remove them from, platform access groups (RES).")
    parser.add_argument("env", nargs="?", help="environment, for example dev")
    parser.add_argument("user", nargs="?", help="user's sign-in name or email address")
    parser.add_argument("access", nargs="?", help="access group keys, comma-separated, for example LLM,MCP,SSO")
    parser.add_argument("--remove", action="store_true", help="revoke instead of grant")
    parser.add_argument("--reason", help="why, for example the approved request's ticket ID (recorded in the access-change log)")
    return parser.parse_args(argv)


def run(argv: list[str]) -> int:
    args = parse_args(argv)
    env = ask(args.env, "Environment (for example dev)")
    groups = load_groups(env)
    print("Access groups: " + "; ".join(f"{k} ({describe(g)})" for k, g in sorted(groups.items())))
    user = validate_user(ask(args.user, "User (sign-in name or email)"))
    keys = parse_access(ask(args.access, f"Access ({', '.join(sorted(groups))}, comma-separated)"), groups)
    reason = ask(args.reason, "Reason (for example the request's ticket ID)")
    if not reason:
        raise AccessError("Give a reason; it is recorded with the change.")

    token = graph_token()
    graph = make_graph(token)
    person = find_user(graph, user)
    change = remove_member if args.remove else add_member
    events = []
    for key in keys:
        outcome = change(graph, groups[key]["object_id"], person["id"])
        print(f"{groups[key]['display_name']}: {outcome} {person.get('displayName', user)} ({describe(groups[key])})")
        events.append(access_event(env, outcome, groups[key], person, token_oid(token), reason))

    namespace, hub = load_audit_hub(env)
    sent = send_or_spool(events, make_sender(namespace, hub, token_for("https://eventhubs.azure.net/.default")))
    print(f"Access-change log: {sent} event(s) sent to {hub}.")

    print("Takes effect on the user's next sign-in or token; a token already issued keeps its groups until it expires (about 1 hour).")
    return 0


def main() -> int:
    try:
        return run(sys.argv[1:])
    except AccessError as error:
        print(f"grant_access: {error}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        return 130


if __name__ == "__main__":
    sys.exit(main())
