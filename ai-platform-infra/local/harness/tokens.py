"""Token validation shared by the APIM stand-in and the gateway.

Mirrors `validate-azure-ad-token`: RS256 signature, tenant, issuer, one of the
API audiences, lifetime. Nothing here logs or returns the raw token.
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Any, Iterable

import jwt
from jwt import PyJWK

CLOCK_SKEW_SECONDS = 60


class TokenRejected(Exception):
    def __init__(self, reason: str) -> None:
        super().__init__(reason)
        self.reason = reason


@dataclass(frozen=True)
class Caller:
    client_id: str
    oid: str
    scopes: tuple[str, ...]
    roles: tuple[str, ...]
    has_scp: bool

    @property
    def delegated(self) -> bool:
        """A user is present when the token carries `scp`, as in the policy's
        `Claims.ContainsKey("scp")` (plan D15)."""
        return self.has_scp

    def has(self, scope: str, role: str) -> bool:
        return scope in self.scopes if self.delegated else role in self.roles


def bearer(header: str | None) -> str | None:
    if not header:
        return None
    scheme, _, value = header.strip().partition(" ")
    if scheme.lower() != "bearer" or not value.strip():
        return None
    return value.strip()


def _split(value: Any) -> tuple[str, ...]:
    if isinstance(value, str):
        return tuple(value.split())
    if isinstance(value, list):
        return tuple(str(v) for v in value)
    return ()


class Validator:
    def __init__(self, tenant_id: str, issuer: str, audiences: Iterable[str],
                 jwks: dict[str, Any]) -> None:
        self._tenant_id = tenant_id.lower()
        self._issuer = issuer
        self._audiences = list(audiences)
        self._keys = {k["kid"]: PyJWK(k, algorithm="RS256") for k in jwks["keys"]}

    def validate(self, token: str) -> Caller:
        try:
            header = jwt.get_unverified_header(token)
            key = self._keys.get(str(header.get("kid")))
            if key is None or header.get("alg") != "RS256":
                raise TokenRejected("unknown signing key or algorithm")
            claims = jwt.decode(token, key=key, algorithms=["RS256"], audience=self._audiences,
                                issuer=self._issuer, leeway=CLOCK_SKEW_SECONDS,
                                options={"require": ["exp", "iss", "aud"]})
        except jwt.PyJWTError as exc:
            raise TokenRejected(type(exc).__name__) from exc
        if str(claims.get("tid", "")).lower() != self._tenant_id or claims.get("ver") != "2.0":
            raise TokenRejected("wrong tenant or token version")
        return Caller(
            client_id=str(claims.get("azp") or claims.get("appid") or "").lower(),
            oid=str(claims.get("oid", "")).lower(),
            scopes=_split(claims.get("scp")),
            roles=_split(claims.get("roles")),
            has_scp="scp" in claims,
        )
