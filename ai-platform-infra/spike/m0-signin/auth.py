"""Entra v2 access-token validation for the stub MCP server.

Checks RS256 signature against the tenant JWKS (cached), issuer, tenant,
audience, lifetime, token version, and the delegated scope or app role.
Nothing in this module logs or returns the raw token.
"""

from __future__ import annotations

import threading
import time
from dataclasses import dataclass
from typing import Any, Callable, Iterable

import httpx
import jwt
from jwt import PyJWK

JwksFetcher = Callable[[str], dict[str, Any]]
Clock = Callable[[], float]

ALLOWED_ALGORITHMS = ("RS256",)
CLOCK_SKEW_SECONDS = 60
MIN_REFRESH_INTERVAL_SECONDS = 300


class TokenError(Exception):
    """Token missing or invalid: answer 401 with error="invalid_token"."""

    status = 401
    error = "invalid_token"

    def __init__(self, reason: str) -> None:
        super().__init__(reason)
        self.reason = reason


class InsufficientScopeError(TokenError):
    """Token valid but lacks the scope or role: answer 403 insufficient_scope."""

    status = 403
    error = "insufficient_scope"


@dataclass(frozen=True)
class Principal:
    """Non-sensitive claims the stub reports back through the whoami tool."""

    oid: str | None
    tid: str | None
    client_id: str | None
    scopes: tuple[str, ...]
    roles: tuple[str, ...]
    token_version: str | None
    audience: str | None
    kind: str

    def as_dict(self) -> dict[str, Any]:
        return {
            "oid": self.oid,
            "tid": self.tid,
            "client_id": self.client_id,
            "scp": list(self.scopes),
            "roles": list(self.roles),
            "ver": self.token_version,
            "aud": self.audience,
            "kind": self.kind,
        }


def fetch_jwks(url: str) -> dict[str, Any]:
    response = httpx.get(url, timeout=5.0)
    response.raise_for_status()
    return response.json()


class JwksCache:
    """Caches signing keys by kid; refetches on TTL expiry or an unknown kid."""

    def __init__(
        self,
        url: str,
        fetch: JwksFetcher = fetch_jwks,
        ttl_seconds: int = 3600,
        clock: Clock = time.monotonic,
    ) -> None:
        self._url = url
        self._fetch = fetch
        self._ttl = ttl_seconds
        self._clock = clock
        self._keys: dict[str, PyJWK] = {}
        self._fetched_at: float | None = None
        self._lock = threading.Lock()

    def _refresh(self) -> None:
        document = self._fetch(self._url)
        keys = {
            entry["kid"]: PyJWK(entry, algorithm="RS256")
            for entry in document.get("keys", [])
            if entry.get("kty") == "RSA" and entry.get("kid")
        }
        self._keys = keys
        self._fetched_at = self._clock()

    def _age(self) -> float:
        return float("inf") if self._fetched_at is None else self._clock() - self._fetched_at

    def get(self, kid: str) -> PyJWK:
        with self._lock:
            if self._age() > self._ttl:
                self._refresh()
            if kid not in self._keys and self._age() > MIN_REFRESH_INTERVAL_SECONDS:
                self._refresh()
            key = self._keys.get(kid)
        if key is None:
            raise TokenError("signing key not found in tenant JWKS")
        return key


def extract_bearer(header_value: str | None) -> str | None:
    """Return the token from an `Authorization: Bearer ...` header, else None."""
    if not header_value:
        return None
    scheme, _, token = header_value.strip().partition(" ")
    if scheme.lower() != "bearer" or not token.strip():
        return None
    return token.strip()


def _split_claim(value: Any) -> tuple[str, ...]:
    if isinstance(value, str):
        return tuple(value.split())
    if isinstance(value, list):
        return tuple(str(item) for item in value)
    return ()


def _peek(token: str) -> tuple[dict[str, Any], dict[str, Any]]:
    try:
        header = jwt.get_unverified_header(token)
        claims = jwt.decode(token, options={"verify_signature": False})
    except jwt.PyJWTError as exc:
        raise TokenError("token is not a well-formed JWT") from exc
    return header, claims


class TokenValidator:
    """Validates Entra v2 access tokens for one API registration."""

    def __init__(
        self,
        issuer: str,
        tenant_id: str,
        audiences: Iterable[str],
        jwks: JwksCache,
        required_scope: str,
        required_role: str,
    ) -> None:
        self._issuer = issuer
        self._tenant_id = tenant_id.lower()
        self._audiences = list(audiences)
        self._jwks = jwks
        self._required_scope = required_scope
        self._required_role = required_role

    def validate(self, token: str) -> Principal:
        header, unverified = _peek(token)
        if header.get("alg") not in ALLOWED_ALGORITHMS:
            raise TokenError(f"algorithm {header.get('alg')!r} not allowed")
        key = self._jwks.get(str(header.get("kid", "")))
        claims = self._decode(token, key, unverified)
        self._check_tenant_and_version(claims)
        principal = _to_principal(claims)
        self._check_permission(principal)
        return principal

    def _decode(self, token: str, key: PyJWK, unverified: dict[str, Any]) -> dict[str, Any]:
        try:
            return jwt.decode(
                token,
                key=key,
                algorithms=list(ALLOWED_ALGORITHMS),
                audience=self._audiences,
                issuer=self._issuer,
                leeway=CLOCK_SKEW_SECONDS,
                options={"require": ["exp", "iss", "aud"]},
            )
        except jwt.ExpiredSignatureError as exc:
            raise TokenError("token expired") from exc
        except jwt.InvalidAudienceError as exc:
            raise TokenError(f"audience {unverified.get('aud')!r} not accepted") from exc
        except jwt.InvalidIssuerError as exc:
            raise TokenError(
                f"issuer {unverified.get('iss')!r} not accepted "
                f"(token ver {unverified.get('ver')!r})"
            ) from exc
        except jwt.PyJWTError as exc:
            raise TokenError(f"token rejected: {type(exc).__name__}") from exc

    def _check_tenant_and_version(self, claims: dict[str, Any]) -> None:
        if str(claims.get("tid", "")).lower() != self._tenant_id:
            raise TokenError("token tenant does not match TENANT_ID")
        if claims.get("ver") != "2.0":
            raise TokenError(f"token ver {claims.get('ver')!r}; v2.0 required")

    def _check_permission(self, principal: Principal) -> None:
        if self._required_scope in principal.scopes:
            return
        if self._required_role in principal.roles:
            return
        raise InsufficientScopeError(
            f"token has neither scp {self._required_scope!r} nor role {self._required_role!r}"
        )


def _to_principal(claims: dict[str, Any]) -> Principal:
    scopes = _split_claim(claims.get("scp"))
    return Principal(
        oid=claims.get("oid"),
        tid=claims.get("tid"),
        client_id=claims.get("azp") or claims.get("appid"),
        scopes=scopes,
        roles=_split_claim(claims.get("roles")),
        token_version=claims.get("ver"),
        audience=claims.get("aud"),
        kind="delegated" if scopes else "app_only",
    )
