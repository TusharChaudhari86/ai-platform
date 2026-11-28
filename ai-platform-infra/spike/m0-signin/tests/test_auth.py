"""Token validation: signature, issuer, audience, lifetime, scope and role."""

from __future__ import annotations

import time

import jwt
import pytest

from auth import InsufficientScopeError, JwksCache, TokenError, extract_bearer
from tests.conftest import API_CLIENT_ID, IDENTIFIER_URI, TENANT


def test_good_delegated_token(validator, make_token):
    principal = validator.validate(make_token())
    assert principal.kind == "delegated"
    assert principal.scopes == ("mcp.invoke",)
    assert principal.tid == TENANT
    assert principal.token_version == "2.0"


def test_identifier_uri_audience_accepted(validator, make_token):
    assert validator.validate(make_token(aud=IDENTIFIER_URI)).audience == IDENTIFIER_URI


def test_client_id_audience_accepted(validator, make_token):
    assert validator.validate(make_token(aud=API_CLIENT_ID)).audience == API_CLIENT_ID


def test_app_only_role_accepted(validator, make_token):
    token = make_token(drop=("scp",), roles=["Mcp.Invoke"], azp=None, appid="app-123")
    principal = validator.validate(token)
    assert principal.kind == "app_only"
    assert principal.roles == ("Mcp.Invoke",)
    assert principal.client_id == "app-123"


def test_wrong_audience_rejected(validator, make_token):
    with pytest.raises(TokenError, match="audience"):
        validator.validate(make_token(aud="api://someone-else"))


def test_wrong_issuer_rejected(validator, make_token):
    with pytest.raises(TokenError, match="issuer"):
        validator.validate(make_token(iss="https://login.microsoftonline.com/other/v2.0"))


def test_v1_issuer_rejected_with_version_hint(validator, make_token):
    with pytest.raises(TokenError, match="ver '1.0'"):
        validator.validate(make_token(iss=f"https://sts.windows.net/{TENANT}/", ver="1.0"))


def test_v1_token_with_v2_issuer_rejected(validator, make_token):
    with pytest.raises(TokenError, match="v2.0 required"):
        validator.validate(make_token(ver="1.0"))


def test_expired_rejected(validator, make_token):
    past = int(time.time()) - 7200
    with pytest.raises(TokenError, match="expired"):
        validator.validate(make_token(iat=past, nbf=past, exp=past + 600))


def test_missing_exp_rejected(validator, make_token):
    with pytest.raises(TokenError):
        validator.validate(make_token(drop=("exp",)))


def test_wrong_tenant_rejected(validator, make_token):
    with pytest.raises(TokenError, match="tenant"):
        validator.validate(make_token(tid="22222222-2222-2222-2222-222222222222"))


def test_missing_scope_is_insufficient_scope(validator, make_token):
    with pytest.raises(InsufficientScopeError) as info:
        validator.validate(make_token(scp="User.Read"))
    assert info.value.status == 403


def test_wrong_role_is_insufficient_scope(validator, make_token):
    with pytest.raises(InsufficientScopeError):
        validator.validate(make_token(drop=("scp",), roles=["Something.Else"]))


def test_scope_among_several_accepted(validator, make_token):
    assert "mcp.invoke" in validator.validate(make_token(scp="openid mcp.invoke")).scopes


def test_signature_from_other_key_rejected(validator, make_token, other_private_key):
    with pytest.raises(TokenError):
        validator.validate(make_token(key=other_private_key))


def test_hs256_rejected():
    token = jwt.encode({"aud": API_CLIENT_ID}, "secret-secret-secret-secret-secret", algorithm="HS256")
    from auth import TokenValidator

    class NeverCalled:
        def get(self, kid):  # pragma: no cover - must not be reached
            raise AssertionError("key lookup must not happen for HS256")

    validator = TokenValidator("iss", TENANT, [API_CLIENT_ID], NeverCalled(), "mcp.invoke", "Mcp.Invoke")
    with pytest.raises(TokenError, match="algorithm"):
        validator.validate(token)


def test_garbage_token_rejected(validator):
    with pytest.raises(TokenError, match="well-formed"):
        validator.validate("not-a-jwt")


def test_unknown_kid_rejected(validator, make_token):
    with pytest.raises(TokenError, match="signing key"):
        validator.validate(make_token(kid="unknown"))


def test_jwks_cached_between_calls(validator, make_token, fetch_calls):
    validator.validate(make_token())
    validator.validate(make_token())
    assert len(fetch_calls) == 1


def test_jwks_refetched_after_ttl(jwks_document):
    now = [1000.0]
    calls: list[str] = []
    cache = JwksCache("https://keys", fetch=lambda url: calls.append(url) or jwks_document,
                      ttl_seconds=60, clock=lambda: now[0])
    cache.get("test-kid-1")
    now[0] += 61
    cache.get("test-kid-1")
    assert len(calls) == 2


def test_unknown_kid_refetch_is_rate_limited(jwks_document):
    now = [1000.0]
    calls: list[str] = []
    cache = JwksCache("https://keys", fetch=lambda url: calls.append(url) or jwks_document,
                      ttl_seconds=86400, clock=lambda: now[0])
    cache.get("test-kid-1")
    with pytest.raises(TokenError):
        cache.get("rotated-kid")
    assert len(calls) == 1
    now[0] += 301
    with pytest.raises(TokenError):
        cache.get("rotated-kid")
    assert len(calls) == 2


@pytest.mark.parametrize("value, expected", [
    ("Bearer abc", "abc"),
    ("bearer abc", "abc"),
    ("Basic abc", None),
    ("Bearer ", None),
    (None, None),
    ("", None),
])
def test_extract_bearer(value, expected):
    assert extract_bearer(value) == expected
