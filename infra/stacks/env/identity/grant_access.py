#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.11"
# dependencies = ["azure-identity>=1.17"]
# ///
"""Grant or revoke a user's platform access by adding or removing them from
an access group (RES), as the access request process (SailPoint) does after an
approval. Stand-in for that process in DEV.

The groups and what each grants (models, MCP servers, SSO apps) come from the
identity stack's `res_groups` output; Terraform never manages membership.

Usage (from infra/):
    stacks/env/identity/grant_access.py dev jdoe@contoso.com LLM,MCP
    stacks/env/identity/grant_access.py dev jdoe@contoso.com SSO --remove
    stacks/env/identity/grant_access.py              # asks for each value

Signs in with your Azure CLI login (DefaultAzureCredential); you must own the
groups (operators do) or hold a directory role that may change membership.
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request
from collections.abc import Callable
from pathlib import Path
from typing import Any

GRAPH = "https://graph.microsoft.com/v1.0"
TF = Path(__file__).resolve().parents[3] / "tf"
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


# --- Wiring -----------------------------------------------------------------------


def load_groups(env: str) -> dict[str, Any]:
    """Access groups from the identity stack's output (names never hard-coded here)."""
    result = subprocess.run([str(TF), env, "identity", "output", "-json", "res_groups"], check=False, capture_output=True, text=True)
    if result.returncode != 0:
        raise AccessError(f"Could not read the identity stack's res_groups output for {env}: {result.stderr.strip()[-300:]}")
    groups = json.loads(result.stdout)
    if not groups:
        raise AccessError(f"No access groups in {env}; set res_groups in environments/{env}/access.tfvars and apply identity.")
    return groups


def graph_token() -> str:
    from azure.identity import DefaultAzureCredential

    return DefaultAzureCredential(exclude_interactive_browser_credential=True).get_token("https://graph.microsoft.com/.default").token


def ask(value: str | None, prompt: str) -> str:
    return value if value else input(f"{prompt}: ").strip()


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Add a user to, or remove them from, platform access groups (RES).")
    parser.add_argument("env", nargs="?", help="environment, for example dev")
    parser.add_argument("user", nargs="?", help="user's sign-in name or email address")
    parser.add_argument("access", nargs="?", help="access group keys, comma-separated, for example LLM,MCP,SSO")
    parser.add_argument("--remove", action="store_true", help="revoke instead of grant")
    return parser.parse_args(argv)


def run(argv: list[str]) -> int:
    args = parse_args(argv)
    env = ask(args.env, "Environment (for example dev)")
    groups = load_groups(env)
    print("Access groups: " + "; ".join(f"{k} ({describe(g)})" for k, g in sorted(groups.items())))
    user = validate_user(ask(args.user, "User (sign-in name or email)"))
    keys = parse_access(ask(args.access, f"Access ({', '.join(sorted(groups))}, comma-separated)"), groups)

    graph = make_graph(graph_token())
    person = find_user(graph, user)
    change = remove_member if args.remove else add_member
    for key in keys:
        outcome = change(graph, groups[key]["object_id"], person["id"])
        print(f"{groups[key]['display_name']}: {outcome} {person.get('displayName', user)} ({describe(groups[key])})")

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
