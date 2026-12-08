"""A small REST client: bearer token from the operator's Azure CLI sign-in, retries
on throttling and transient errors, paging, and ARM's asynchronous operations."""

import time
from collections.abc import Callable
from dataclasses import dataclass, field
from typing import Any

import httpx

RETRY_STATUSES = {429, 500, 502, 503, 504}
MAX_ATTEMPTS = 5
TokenSource = Callable[[], str]


class RestError(RuntimeError):
    def __init__(self, method: str, url: str, status: int, body: str) -> None:
        super().__init__(f"{method} {url.split('?')[0]} -> {status}: {body[:400]}")
        self.status = status
        self.body = body


def azure_cli_token(scope: str) -> TokenSource:
    """The operator's own `az login`; tokens are cached until a minute before they expire."""
    from azure.identity import AzureCliCredential

    credential = AzureCliCredential(process_timeout=30)
    cached: dict[str, Any] = {}

    def token() -> str:
        if not cached or cached["expires_on"] - 60 < time.time():
            access = credential.get_token(scope)
            cached.update(token=access.token, expires_on=access.expires_on)
        return str(cached["token"])

    return token


@dataclass
class Rest:
    base: str
    token: TokenSource
    client: httpx.Client = field(default_factory=lambda: httpx.Client(timeout=60))
    sleep: Callable[[float], None] = time.sleep

    def request(
        self,
        method: str,
        path: str,
        body: Any = None,
        headers: dict[str, str] | None = None,
        params: dict[str, str] | None = None,
    ) -> httpx.Response:
        url = path if path.startswith("https://") else f"{self.base}{path}"
        for attempt in range(1, MAX_ATTEMPTS + 1):
            response = self.client.request(
                method,
                url,
                json=body,
                params=params,
                headers={"Authorization": f"Bearer {self.token()}", **(headers or {})},
            )
            if response.status_code not in RETRY_STATUSES or attempt == MAX_ATTEMPTS:
                return response
            self.sleep(_retry_after(response, attempt))
        raise AssertionError("unreachable")

    def call(self, method: str, path: str, body: Any = None, **kwargs: Any) -> Any:
        """JSON response, or None for 204; raises RestError for any other failure."""
        response = self.request(method, path, body, **kwargs)
        if response.status_code >= 400:
            raise RestError(method, str(response.url), response.status_code, response.text)
        return response.json() if response.content else None

    def get_or_none(self, path: str, **kwargs: Any) -> Any:
        response = self.request("GET", path, **kwargs)
        if response.status_code == 404:
            return None
        if response.status_code >= 400:
            raise RestError("GET", str(response.url), response.status_code, response.text)
        return response.json()

    def get_all(self, path: str, **kwargs: Any) -> list[Any]:
        items: list[Any] = []
        page = self.call("GET", path, **kwargs)
        while True:
            items += page.get("value", [])
            link = page.get("@odata.nextLink") or page.get("nextLink")
            if not link:
                return items
            page = self.call("GET", link, headers=kwargs.get("headers"))

    def wait(self, response: httpx.Response, timeout: float = 600) -> None:
        """ARM 202: poll Azure-AsyncOperation (or Location) until the operation ends."""
        url = response.headers.get("Azure-AsyncOperation") or response.headers.get("Location")
        deadline = time.monotonic() + timeout
        while url:
            if time.monotonic() > deadline:
                raise RestError("POLL", url, 408, "operation did not finish in time")
            self.sleep(float(response.headers.get("Retry-After", "5")))
            response = self.request("GET", url)
            if response.status_code == 202:
                continue
            if response.status_code >= 400:
                raise RestError("POLL", url, response.status_code, response.text)
            status = (response.json() if response.content else {}).get("status", "Succeeded")
            if status in ("Succeeded", "Completed"):
                return
            if status in ("Failed", "Canceled"):
                raise RestError("POLL", url, 500, response.text)


def _retry_after(response: httpx.Response, attempt: int) -> float:
    try:
        return min(float(response.headers.get("Retry-After", "")), 60.0)
    except ValueError:
        return float(min(2**attempt, 30))
