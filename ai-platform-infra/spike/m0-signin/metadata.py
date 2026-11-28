"""RFC 9728 protected resource metadata and RFC 6750 WWW-Authenticate challenges."""

from __future__ import annotations

from typing import Any

from config import Settings

ERROR_DESCRIPTIONS = {
    "invalid_token": "The access token is missing, invalid or expired",
    "insufficient_scope": "The access token lacks the required scope or app role",
}


def protected_resource_metadata(settings: Settings, server: str) -> dict[str, Any]:
    """Metadata document for one server path.

    `resource` must equal the URL the user configures in the client, including
    the path (Claude connector docs; MCP authorization spec).
    """
    return {
        "resource": settings.resource_url(server),
        "authorization_servers": [settings.authorization_server],
        "scopes_supported": [settings.scope_for(server)],
        "bearer_methods_supported": ["header"],
        "resource_name": f"AI platform M0 stub ({server})",
    }


def www_authenticate(settings: Settings, server: str, error: str | None = None) -> str:
    """Bearer challenge pointing at the server's metadata document.

    No `error` attribute when the request carried no token (RFC 6750 §3.1).
    """
    params: list[str] = []
    if error:
        params.append(f'error="{error}"')
        params.append(f'error_description="{ERROR_DESCRIPTIONS.get(error, error)}"')
    params.append(f'resource_metadata="{settings.metadata_url(server)}"')
    params.append(f'scope="{settings.scope_for(server)}"')
    return "Bearer " + ", ".join(params)
