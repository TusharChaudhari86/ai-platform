"""The REST clients: request shapes against httpx.MockTransport, no network."""

import json
from collections.abc import Callable

import httpx
import pytest

from admin_ui.arm_client import ArmApim
from admin_ui.graph_client import GraphDirectory
from admin_ui.http import Rest, RestError

APIM_ID = "/subscriptions/s/resourceGroups/rg/providers/Microsoft.ApiManagement/service/apim"
Handler = Callable[[httpx.Request], httpx.Response]


def rest(base: str, handler: Handler, seen: list[httpx.Request]) -> Rest:
    def record(request: httpx.Request) -> httpx.Response:
        seen.append(request)
        return handler(request)

    return Rest(base, lambda: "tok", httpx.Client(transport=httpx.MockTransport(record)), sleep=lambda _s: None)


def test_throttling_is_retried_after_the_announced_delay() -> None:
    seen: list[httpx.Request] = []
    answers = iter([httpx.Response(429, headers={"Retry-After": "2"}), httpx.Response(200, json={"ok": 1})])
    client = rest("https://x", lambda _r: next(answers), seen)
    assert client.call("GET", "/a") == {"ok": 1} and len(seen) == 2


def test_errors_carry_status_and_body() -> None:
    client = rest("https://x", lambda _r: httpx.Response(403, text="denied"), [])
    with pytest.raises(RestError) as error:
        client.call("GET", "/a")
    assert error.value.status == 403 and "denied" in str(error.value)


def test_pages_are_followed() -> None:
    pages = {
        "/items": {"value": [1], "@odata.nextLink": "https://x/items?page=2"},
        "/items?page=2": {"value": [2]},
    }
    client = rest("https://x", lambda r: httpx.Response(200, json=pages[r.url.raw_path.decode()]), [])
    assert client.get_all("/items") == [1, 2]


def test_upsert_app_uses_the_unique_name_and_create_if_missing() -> None:
    seen: list[httpx.Request] = []

    def handler(request: httpx.Request) -> httpx.Response:
        if request.method == "PATCH":
            return httpx.Response(204)
        return httpx.Response(200, json={"id": "o1", "appId": "a1"})

    graph = GraphDirectory(rest("https://graph.microsoft.com/v1.0", handler, seen))
    assert graph.upsert_app("aiplat-platform-api-dev", {"displayName": "x"}) == {"id": "o1", "appId": "a1"}
    assert seen[0].headers["prefer"] == "create-if-missing"
    assert "applications(uniqueName='aiplat-platform-api-dev')" in str(seen[0].url)


def test_adding_an_existing_owner_or_member_is_not_an_error() -> None:
    body = {
        "error": {"message": "One or more added object references already exist for the following modified properties"}
    }
    graph = GraphDirectory(rest("https://g", lambda _r: httpx.Response(400, json=body), []))
    graph.add_owner("applications", "o1", "u1")
    graph.add_member("g1", "u1")
    other = GraphDirectory(rest("https://g", lambda _r: httpx.Response(400, json={"error": "bad"}), []))
    with pytest.raises(RestError):
        other.add_member("g1", "u1")


def test_only_tenant_wide_grants_are_managed() -> None:
    grants = {"value": [{"id": "1", "consentType": "AllPrincipals"}, {"id": "2", "consentType": "Principal"}]}
    graph = GraphDirectory(rest("https://g", lambda _r: httpx.Response(200, json=grants), []))
    assert [g["id"] for g in graph.grants("c1")] == ["1"]


def test_a_missing_user_or_app_is_none() -> None:
    graph = GraphDirectory(rest("https://g", lambda _r: httpx.Response(404, json={}), []))
    assert graph.resolve_user("ghost@contoso.example") is None
    assert graph.find_app("nope") is None and graph.find_sp("a1") is None


def test_federated_credential_update_keeps_its_name() -> None:
    seen: list[httpx.Request] = []
    graph = GraphDirectory(rest("https://g", lambda _r: httpx.Response(204), seen))
    graph.put_credential("o1", {"name": "apim-token-exchange", "subject": "s"}, "f1")
    assert seen[0].method == "PATCH" and json.loads(seen[0].content) == {"subject": "s"}


def test_apim_deletes_need_if_match() -> None:
    seen: list[httpx.Request] = []
    apim = ArmApim(APIM_ID, rest("https://management.azure.com", lambda _r: httpx.Response(200), seen))
    apim.delete("apis/mcp-echo")
    assert seen[0].headers["if-match"] == "*" and seen[0].url.params["api-version"] == "2024-05-01"
    assert seen[0].url.path.endswith("/service/apim/apis/mcp-echo")


def test_apim_put_waits_for_asynchronous_operations() -> None:
    seen: list[httpx.Request] = []

    def handler(request: httpx.Request) -> httpx.Response:
        if request.method == "PUT":
            return httpx.Response(202, headers={"Azure-AsyncOperation": "https://management.azure.com/op/1"})
        if "/op/1" in str(request.url):
            return httpx.Response(200, json={"status": "Succeeded"})
        return httpx.Response(200, json={"name": "kill-switch-global", "properties": {"value": "false"}})

    apim = ArmApim(APIM_ID, rest("https://management.azure.com", handler, seen))
    assert apim.put("namedValues/kill-switch-global", {"value": "false"})["name"] == "kill-switch-global"
    assert [r.method for r in seen] == ["PUT", "GET", "GET"]


def test_apim_policies_are_read_and_written_as_raw_xml() -> None:
    seen: list[httpx.Request] = []

    def handler(request: httpx.Request) -> httpx.Response:
        if request.method == "GET":
            return httpx.Response(200, json={"properties": {"value": "<policies/>"}})
        return httpx.Response(201, json={})

    apim = ArmApim(APIM_ID, rest("https://management.azure.com", handler, seen))
    assert apim.get_policy("apis/llm/policies/policy") == "<policies/>"
    assert seen[0].url.params["format"] == "rawxml"
    apim.put_policy("policyFragments/aiplat-edge-event", "<fragment/>")
    body = json.loads(seen[1].content)["properties"]
    assert body["format"] == "rawxml" and body["value"] == "<fragment/>" and "description" in body


def test_apim_client_only_takes_an_apim_resource_id() -> None:
    with pytest.raises(ValueError):
        ArmApim("/subscriptions/s/resourceGroups/rg/providers/Microsoft.Storage/storageAccounts/x")


def test_listing_under_an_api_that_does_not_exist_yet_is_empty() -> None:
    body = {"error": {"code": "ResourceNotFound", "message": "Api not found."}}
    apim = ArmApim(APIM_ID, rest("https://management.azure.com", lambda _r: httpx.Response(404, json=body), []))
    assert apim.list("apis/llm/operations") == []


def test_api_policies_may_come_back_as_raw_xml() -> None:
    raw = httpx.Response(
        200, text="<policies/>", headers={"Content-Type": "application/vnd.ms-azure-apim.policy.raw+xml"}
    )
    apim = ArmApim(APIM_ID, rest("https://management.azure.com", lambda _r: raw, []))
    assert apim.get_policy("apis/llm/policies/policy") == "<policies/>"
