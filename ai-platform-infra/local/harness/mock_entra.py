"""Stand-in for Microsoft Entra ID: one signing key, a JWKS and v2 access tokens.

Tokens carry the claims the platform reads (plan D15): `scp` for users,
`roles` for apps, `azp`, `oid`, `tid`, `ver`. It does not reproduce consent,
assignment-required or identifier-URI checks; those need a real tenant (G7).
"""

from __future__ import annotations

import json
import time
import uuid
from dataclasses import dataclass, field
from typing import Any
from urllib.parse import parse_qs

import jwt
from cryptography.hazmat.primitives.asymmetric import rsa
from jwt.algorithms import RSAAlgorithm
from starlette.applications import Starlette
from starlette.requests import Request
from starlette.responses import JSONResponse
from starlette.routing import Route

TOKEN_LIFETIME_SECONDS = 3600


@dataclass(frozen=True)
class Persona:
    """A caller the harness can mint tokens for."""

    name: str
    client_id: str
    oid: str
    scopes: tuple[str, ...] = ()
    roles: tuple[str, ...] = ()

    @property
    def delegated(self) -> bool:
        return bool(self.scopes)


VDI_CLIENT_ID = "0f0f0f0f-0000-4000-8000-00000000c1d1"
CONNECTOR_CLIENT_ID = "0f0f0f0f-0000-4000-8000-00000000c0c0"
CHATBOT_CLIENT_ID = "0f0f0f0f-0000-4000-8000-0000000c4a75"
BATCH_CLIENT_ID = "0f0f0f0f-0000-4000-8000-00000000ba7c"

PERSONAS: dict[str, Persona] = {
    p.name: p
    for p in (
        # Claude Code on VDI: shared public client, user carries the scopes.
        Persona("vdi-user", VDI_CLIENT_ID, "a1a1a1a1-0000-4000-8000-000000000001",
                scopes=("mcp.invoke", "llm.invoke.standard")),
        Persona("power-user", VDI_CLIENT_ID, "a1a1a1a1-0000-4000-8000-000000000002",
                scopes=("mcp.invoke", "llm.invoke.high")),
        # Signed in, but never granted MCP.
        Persona("llm-only-user", CONNECTOR_CLIENT_ID, "a1a1a1a1-0000-4000-8000-000000000003",
                scopes=("llm.invoke.standard",)),
        # Org chatbot calling as itself.
        Persona("chatbot-app", CHATBOT_CLIENT_ID, "b2b2b2b2-0000-4000-8000-000000000001",
                roles=("Mcp.Invoke", "Llm.Invoke.Standard")),
        # App registered but granted nothing.
        Persona("unassigned-app", BATCH_CLIENT_ID, "b2b2b2b2-0000-4000-8000-000000000002"),
    )
}


@dataclass
class MockEntra:
    tenant_id: str
    api_client_id: str
    identifier_uri: str
    kid: str = "local-kid-1"
    _key: rsa.RSAPrivateKey = field(
        default_factory=lambda: rsa.generate_private_key(public_exponent=65537, key_size=2048),
        repr=False,
    )

    @property
    def issuer(self) -> str:
        return f"https://login.microsoftonline.com/{self.tenant_id}/v2.0"

    @property
    def audiences(self) -> tuple[str, str]:
        return (self.identifier_uri, self.api_client_id)

    def jwks(self) -> dict[str, Any]:
        jwk = json.loads(RSAAlgorithm.to_jwk(self._key.public_key()))
        return {"keys": [{**jwk, "kid": self.kid, "use": "sig", "alg": "RS256"}]}

    def issue(self, persona: str | Persona, signing_key: rsa.RSAPrivateKey | None = None,
              **overrides: Any) -> str:
        """Mint a v2 access token. `overrides` replace or add claims (None removes)."""
        who = PERSONAS[persona] if isinstance(persona, str) else persona
        now = int(time.time())
        claims: dict[str, Any] = {
            "aud": self.api_client_id,
            "iss": self.issuer,
            "iat": now,
            "nbf": now,
            "exp": now + TOKEN_LIFETIME_SECONDS,
            "tid": self.tenant_id,
            "oid": who.oid,
            "azp": who.client_id,
            "ver": "2.0",
            "uti": uuid.uuid4().hex,
        }
        if who.scopes:
            claims["scp"] = " ".join(who.scopes)
        if who.roles:
            claims["roles"] = list(who.roles)
        merged = {k: v for k, v in {**claims, **overrides}.items() if v is not None}
        return jwt.encode(merged, signing_key or self._key, algorithm="RS256",
                          headers={"kid": self.kid})

    def app(self) -> Starlette:
        """JWKS and a persona token endpoint, for manual runs with run_local.py."""

        async def keys(_: Request) -> JSONResponse:
            return JSONResponse(self.jwks())

        async def token(request: Request) -> JSONResponse:
            form = parse_qs((await request.body()).decode("utf-8", "replace"))
            name = form.get("persona", [""])[0]
            if name not in PERSONAS:
                return JSONResponse(
                    {"error": "invalid_request", "personas": sorted(PERSONAS)}, status_code=400
                )
            return JSONResponse(
                {"token_type": "Bearer", "expires_in": TOKEN_LIFETIME_SECONDS,
                 "access_token": self.issue(name)}
            )

        return Starlette(routes=[
            Route(f"/{self.tenant_id}/discovery/v2.0/keys", keys, methods=["GET"]),
            Route(f"/{self.tenant_id}/oauth2/v2.0/token", token, methods=["POST"]),
        ])
