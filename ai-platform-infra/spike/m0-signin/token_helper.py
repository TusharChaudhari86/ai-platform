"""Claude Code `headersHelper` for the VDI path (M0 sign-in spike, gate G7).

Gets the signed-in user's Entra token for the platform API through the
Windows WAM broker (MSAL Python, enable_broker_on_windows) and prints the
JSON object Claude Code expects on stdout:

    {"Authorization": "Bearer <token>"}

Claude Code runs the helper at connect and reconnect, gives it 10 seconds,
and does not cache the output. The token lives only in this process's
memory and on stdout: MSAL's default in-memory cache is used, nothing is
written to disk, and errors go to stderr without token material.

Silent first: `acquire_token_interactive(prompt="none")` with the broker
asks WAM for the default OS account without UI (MSAL 1.39 source,
_acquire_token_interactive_via_broker). Interactive UI only with
--allow-interactive, which is meant for a one-off manual run, not for the
headersHelper (the 10-second limit makes UI there unreliable).
"""

from __future__ import annotations

import argparse
import json
import logging
import os
import sys
from typing import Any, Protocol, Sequence

EXIT_OK = 0
EXIT_FAILED = 1
EXIT_USAGE = 2


class HelperError(Exception):
    """A failure that is safe to print (contains no token material)."""


class TokenApp(Protocol):
    CONSOLE_WINDOW_HANDLE: Any

    def acquire_token_interactive(self, scopes: list[str], **kwargs: Any) -> dict[str, Any]: ...


def build_app(client_id: str, tenant_id: str) -> TokenApp:
    import msal  # imported lazily so the helper fails with a clear message if missing

    return msal.PublicClientApplication(
        client_id,
        authority=f"https://login.microsoftonline.com/{tenant_id}",
        enable_broker_on_windows=True,
    )


def broker_active(app: Any) -> bool:
    # MSAL exposes no public flag; _enable_broker is False when WAM failed to
    # initialise and MSAL silently fell back to the browser flow.
    return bool(getattr(app, "_enable_broker", False))


def _describe(result: dict[str, Any]) -> str:
    error = result.get("error", "unknown_error")
    description = str(result.get("error_description", "")).splitlines()
    return f"{error}: {description[0] if description else 'no description'}"


def acquire_token(app: TokenApp, scopes: list[str], allow_interactive: bool,
                  login_hint: str | None = None) -> dict[str, Any]:
    """Return MSAL's result dict containing an access token, or raise HelperError."""
    common = {"parent_window_handle": app.CONSOLE_WINDOW_HANDLE, "login_hint": login_hint}
    result = app.acquire_token_interactive(scopes, prompt="none", **common)
    if "access_token" in result:
        return result
    if not allow_interactive:
        raise HelperError(f"silent WAM sign-in failed ({_describe(result)}); "
                          "run once with --allow-interactive from a terminal")
    result = app.acquire_token_interactive(scopes, **common)
    if "access_token" in result:
        return result
    raise HelperError(f"interactive sign-in failed ({_describe(result)})")


def render_headers(access_token: str) -> str:
    """The exact stdout format for Claude Code's headersHelper."""
    return json.dumps({"Authorization": f"Bearer {access_token}"})


def render_check(result: dict[str, Any]) -> str:
    """Non-sensitive summary for --check: never includes the token."""
    return json.dumps({
        "token_type": result.get("token_type"),
        "expires_in": result.get("expires_in"),
        "scope": result.get("scope"),
        "token_source": result.get("token_source"),
    })


def parse_args(argv: Sequence[str]) -> argparse.Namespace:
    env = os.environ
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--client-id", default=env.get("AIPLAT_CLIENT_ID"),
                        help="VDI public client ID (env AIPLAT_CLIENT_ID)")
    parser.add_argument("--tenant-id", default=env.get("AIPLAT_TENANT_ID"),
                        help="Tenant GUID (env AIPLAT_TENANT_ID)")
    parser.add_argument("--scope", default=env.get("AIPLAT_SCOPE"),
                        help="Fully qualified scope, e.g. api://<tenant>/ai-platform-dev/mcp.invoke")
    parser.add_argument("--login-hint", default=env.get("AIPLAT_LOGIN_HINT"))
    parser.add_argument("--allow-interactive", action="store_true",
                        default=env.get("AIPLAT_ALLOW_INTERACTIVE") == "1",
                        help="Fall back to WAM UI. Use from a terminal, not from headersHelper.")
    parser.add_argument("--check", action="store_true",
                        help="Print a token summary (no token) instead of headers.")
    return parser.parse_args(argv)


def _validate(args: argparse.Namespace) -> None:
    missing = [name for name in ("client_id", "tenant_id", "scope") if not getattr(args, name)]
    if missing:
        raise HelperError(f"missing required settings: {', '.join(missing)}")


def run(args: argparse.Namespace, app: TokenApp | None = None,
        platform: str = sys.platform) -> str:
    """Return the stdout text. Raises HelperError on any failure."""
    _validate(args)
    if platform != "win32" and not args.allow_interactive:
        raise HelperError("WAM is Windows-only; on other platforms pass --allow-interactive")
    app = app or build_app(args.client_id, args.tenant_id)
    if platform == "win32" and not broker_active(app) and not args.allow_interactive:
        raise HelperError("WAM broker unavailable (is msal[broker] installed?)")
    result = acquire_token(app, [args.scope], args.allow_interactive, args.login_hint)
    return render_check(result) if args.check else render_headers(result["access_token"])


def main(argv: Sequence[str] | None = None) -> int:
    logging.basicConfig(level=logging.WARNING, stream=sys.stderr)
    args = parse_args(sys.argv[1:] if argv is None else argv)
    try:
        output = run(args)
    except HelperError as exc:
        print(f"token_helper: {exc}", file=sys.stderr)
        return EXIT_USAGE if "missing required" in str(exc) else EXIT_FAILED
    except Exception as exc:  # boundary: report the type only, never the message payload
        print(f"token_helper: unexpected {type(exc).__name__}", file=sys.stderr)
        return EXIT_FAILED
    sys.stdout.write(output)
    sys.stdout.flush()
    return EXIT_OK


if __name__ == "__main__":
    sys.exit(main())
