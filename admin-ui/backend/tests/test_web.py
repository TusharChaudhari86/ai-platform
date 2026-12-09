"""The local web API: host and session guards, editing, plan and apply."""

from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from admin_ui.web import COOKIE, create_app
from tests.factories import access_dict
from tests.test_service import Env

SESSION = "s" * 43


@pytest.fixture
def env(tmp_path: Path) -> Env:
    return Env(tmp_path)


def client(env: Env, host: str = "127.0.0.1", session: str | None = SESSION) -> TestClient:
    static = env.service.workspace.root / "out"
    static.mkdir(exist_ok=True)
    (static / "index.html").write_text("<html>admin</html>")
    c = TestClient(create_app(env.service, static_dir=static, session=SESSION), base_url=f"http://{host}:8600")
    if session:
        c.cookies.set(COOKIE, session)
    return c


def test_the_page_sets_a_strict_http_only_session_cookie(env: Env) -> None:
    response = client(env, session=None).get("/")
    assert response.status_code == 200 and "admin" in response.text
    cookie = response.headers["set-cookie"]
    assert f"{COOKIE}={SESSION}" in cookie and "HttpOnly" in cookie and "SameSite=strict" in cookie
    assert response.headers["x-frame-options"] == "DENY"


def test_api_calls_need_the_session(env: Env) -> None:
    assert client(env, session=None).get("/api/config").status_code == 401
    assert client(env, session="wrong").get("/api/config").status_code == 401


def test_other_hosts_are_refused(env: Env) -> None:
    assert client(env, host="evil.example").get("/api/config").status_code == 403


def test_config_shows_platform_and_access(env: Env) -> None:
    body = client(env).get("/api/config").json()
    assert body["environment"] == "dev" and "LLM" in body["access"]["groups"]
    assert body["platform"]["apim"]["kill_switch_seed"]["global"] == "false"


def test_add_edit_and_remove_a_server(env: Env) -> None:
    c = client(env)
    assert (
        c.put("/api/config/mcp_servers/github", json={"backend": "mcp-gateway", "groups": ["MCP"]}).status_code == 200
    )
    assert "github" in env.service.access().mcp_servers
    assert c.delete("/api/config/mcp_servers/github").status_code == 200
    assert "github" not in env.service.access().mcp_servers
    assert c.delete("/api/config/mcp_servers/github").status_code == 404


@pytest.mark.parametrize(
    ("path", "body", "status"),
    [
        ("/api/config/mcp_servers/bad%20name", {"backend": "mcp-gateway"}, 422),
        ("/api/config/mcp_servers/x", {"backend": "http://169.254.169.254"}, 400),
        ("/api/config/mcp_servers/x", {"backend": "mcp-gateway", "groups": ["NOPE"]}, 400),
        ("/api/config/groups/lower", {"description": "d"}, 422),
        ("/api/config/nothing/x", {}, 404),
        ("/api/config/groups/NEW", {"description": "d", "extra": 1}, 422),
    ],
)
def test_invalid_edits_are_refused_and_nothing_is_saved(
    env: Env, path: str, body: dict[str, object], status: int
) -> None:
    before = env.service.access()
    assert client(env).put(path, json=body).status_code == status
    assert env.service.access() == before


def test_plan_then_apply_and_outputs(env: Env) -> None:
    c = client(env)
    assert c.get("/api/outputs").status_code == 404
    plan = c.post("/api/plan?rebuild=true").json()
    assert plan["changes"] and len(plan["fingerprint"]) == 64
    applied = c.post("/api/apply", json={"fingerprint": plan["fingerprint"], "rebuild": True}).json()
    assert len(applied["applied"]) == len(plan["changes"])
    assert c.get("/api/outputs").json()["environment"] == "dev"


def test_a_stale_plan_is_a_conflict(env: Env) -> None:
    response = client(env).post("/api/apply", json={"fingerprint": "0" * 64, "rebuild": True})
    assert response.status_code == 409 and "plan changed" in response.json()["error"]


def test_approvals_through_the_api(tmp_path: Path) -> None:
    from tests.factories import platform_dict

    env = Env(tmp_path, {**platform_dict(), "approvals": {"require_distinct_approver": True}})
    c = client(env)
    fingerprint = c.post("/api/plan?rebuild=true").json()["fingerprint"]
    assert c.post("/api/apply", json={"fingerprint": fingerprint, "rebuild": True}).status_code == 403
    assert c.post(f"/api/requests/{fingerprint}").status_code == 200
    assert c.post(f"/api/requests/{fingerprint}/approve").status_code == 403
    assert c.post("/api/requests/not-hex/approve").status_code == 422


def test_saving_keeps_the_file_valid(env: Env) -> None:
    client(env).put("/api/config/groups/NEW", json={"description": "New group."})
    data = access_dict()
    assert set(env.service.access().groups) == {*data["groups"], "NEW"}


def test_the_page_may_run_its_own_inline_scripts_and_nothing_else(env: Env) -> None:
    import base64
    import hashlib

    static = env.service.workspace.root / "out"
    static.mkdir(exist_ok=True)
    script = 'self.__next_f.push([1,"x"])'
    (static / "index.html").write_text(f'<html><script>{script}</script><script src="/a.js"></script></html>')
    c = TestClient(create_app(env.service, static_dir=static, session=SESSION), base_url="http://127.0.0.1:8600")
    policy = c.get("/").headers["content-security-policy"]
    digest = base64.b64encode(hashlib.sha256(script.encode()).digest()).decode()
    assert f"script-src 'self' 'sha256-{digest}'" in policy
    assert "unsafe-inline" not in policy.split("script-src")[1].split(";")[0]


def test_status_shows_unapplied_edits_until_the_next_apply(env: Env) -> None:
    c = client(env)
    assert c.get("/api/status").json()["unapplied"] is True  # never applied
    fingerprint = c.post("/api/plan?rebuild=true").json()["fingerprint"]
    c.post("/api/apply", json={"fingerprint": fingerprint, "rebuild": True})
    status = c.get("/api/status").json()
    assert status["unapplied"] is False and status["last_apply"]["changes"] > 0
    c.put("/api/config/groups/NEW", json={"description": "New group."})
    assert c.get("/api/status").json()["unapplied"] is True


def test_history_lists_applies_newest_first(env: Env) -> None:
    c = client(env)
    assert c.get("/api/history").json() == []
    c.post("/api/apply", json={"fingerprint": c.post("/api/plan?rebuild=true").json()["fingerprint"], "rebuild": True})
    history = c.get("/api/history").json()
    assert len(history) == 1 and history[0]["changes"] > 0 and "time" in history[0]


def test_catalog_lists_procured_models(env: Env) -> None:
    assert client(env).get("/api/catalog").json() == {"deployments": ["gpt-5-mini"]}


def test_the_router_mounts_under_any_prefix(env: Env) -> None:
    from fastapi import FastAPI

    from admin_ui.web import admin_router, install_error_handlers, install_guard

    app = FastAPI()
    install_error_handlers(app)
    install_guard(app, SESSION, api_prefixes=("/api/admin/",), static_dir=None)
    app.include_router(admin_router(env.service), prefix="/api/admin")
    c = TestClient(app, base_url="http://127.0.0.1:8500")
    assert c.get("/api/admin/config").status_code == 401
    c.cookies.set(COOKIE, SESSION)
    assert c.get("/api/admin/config").json()["environment"] == "dev"


def test_apim_live_through_the_api(env: Env) -> None:
    c = client(env)
    c.post("/api/apply", json={"fingerprint": c.post("/api/plan?rebuild=true").json()["fingerprint"], "rebuild": True})
    assert c.put("/api/apim/apis/orders", json={"displayName": "Orders", "path": "shop/orders"}).status_code == 200
    assert c.get("/api/apim/apis/orders").json()["policy"]["mode"] == "custom"
    op = {"displayName": "List", "method": "GET", "urlTemplate": "/orders"}
    assert c.put("/api/apim/apis/orders/operations/list", json=op).status_code == 200
    form = {"form": {"template": "custom", "custom": {"auth": "none", "rate_limit": {"calls": 3, "period": 60}}}}
    preview = c.post("/api/apim/policy/preview", params={"api": "orders"}, json=form).json()
    assert 'calls="3"' in preview["proposed"]
    assert c.put("/api/apim/policy", params={"api": "orders"}, json=form).status_code == 200
    evil = {"xml": '<policies><inbound><set-backend-service base-url="https://evil.example" /></inbound></policies>'}
    refused = c.put("/api/apim/policy", params={"api": "orders"}, json=evil)
    assert refused.status_code == 400 and "evil.example" in refused.json()["error"]
    assert "orders" in [a["name"] for a in c.get("/api/apim").json()["apis"]]
    assert c.get("/api/apim/apis/nope").status_code == 404
    assert c.put("/api/apim/backends/x", json={"url": "http://169.254.169.254/"}).status_code == 400
    wrong = {"form": {"template": "llm", "llm": {"model_groups": {}, "tokens_per_minute": 1}}}
    assert c.put("/api/apim/policy", json=wrong).status_code == 400
    assert c.delete("/api/apim/apis/orders").status_code == 200


def test_entra_live_through_the_api(env: Env) -> None:
    vault = env.vault
    c = client(env)
    c.post("/api/apply", json={"fingerprint": c.post("/api/plan?rebuild=true").json()["fingerprint"], "rebuild": True})
    created = c.post("/api/entra/apps", json={"name": "orders-dev"}).json()
    oid = created["id"]
    assert (
        c.put(f"/api/entra/apps/{oid}/redirects", json={"web": ["https://orders.contoso.example/cb"]}).status_code
        == 200
    )
    perms = {"permissions": [{"api": "platform", "type": "Scope", "value": "llm.invoke"}]}
    assert c.put(f"/api/entra/apps/{oid}/permissions", json=perms).status_code == 200
    assert c.post(f"/api/entra/apps/{oid}/consent").json()["granted"]
    secret = c.post(f"/api/entra/apps/{oid}/secrets", json={"display_name": "ci", "days": 30}).json()
    assert "secret" not in {k for k in secret if k != "vault_secret"} and vault.secrets
    detail = c.get(f"/api/entra/apps/{oid}").json()
    assert (
        detail["redirects"]["web"] == ["https://orders.contoso.example/cb"]
        and detail["secrets"][0]["displayName"] == "ci"
    )
    assert c.put(f"/api/entra/apps/{oid}/redirects", json={"web": ["http://evil.example"]}).status_code == 422
    assert c.get("/api/entra/apps/not-a-guid").status_code == 422
    group = c.post("/api/entra/groups", json={"key": "ORDERS", "description": "Orders"}).json()
    assert c.post(f"/api/entra/groups/{group['id']}/members", json={"user": "jdoe@contoso.example"}).status_code == 200
    assert c.post(f"/api/entra/groups/{group['id']}/members", json={"user": "ghost@contoso.example"}).status_code == 404
    assert len(c.get(f"/api/entra/groups/{group['id']}").json()["members"]) == 1
    assert c.get("/api/entra/lookup", params={"user": "jdoe@contoso.example"}).json()["found"] is True
    assert c.post("/api/outputs/refresh").json()["apps"]["orders-dev"]["kind"] == "sso"
    assert c.delete(f"/api/entra/apps/{oid}").status_code == 200
