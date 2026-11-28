"""Tests for cost_estimate.py. Offline: the price API is replaced by fixtures.
Run: pytest scripts/m0/tests"""
from __future__ import annotations

import datetime as dt
import io
import json
import sys
import urllib.error
from collections.abc import Mapping
from pathlib import Path
from typing import Any
from urllib.parse import parse_qs, urlsplit

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import cost_estimate as ce  # noqa: E402

FIXTURES = Path(__file__).parent / "fixtures"
SMALL = FIXTURES / "sizing_small.toml"
TODAY = dt.date(2026, 11, 29)


def fixture_fetcher(calls: list[str] | None = None) -> ce.Fetcher:
    prices = json.loads((FIXTURES / "prices.json").read_text())

    def fetch(url: str) -> Mapping[str, Any]:
        if calls is not None:
            calls.append(url)
        query = parse_qs(urlsplit(url).query)
        assert query["currencyCode"] == ["USD"]
        return prices[query["$filter"][0]]

    return fetch


def item(**overrides: Any) -> dict[str, Any]:
    raw: dict[str, Any] = {
        "name": "x", "count": 1, "units_each": 1, "unit": "1 Hour", "filter": {"serviceName": "S"},
    }
    raw.update(overrides)
    return raw


def tier(price: float, minimum: float = 0.0, meter: str = "m", unit: str = "1 GB") -> dict[str, Any]:
    return {"meterId": meter, "meterName": meter, "productName": "p", "unitOfMeasure": unit,
            "retailPrice": price, "tierMinimumUnits": minimum}


# --- sizing -----------------------------------------------------------------


def test_repo_sizing_loads_and_covers_required_lines() -> None:
    sizing = ce.load_sizing(ce.DEFAULT_SIZING)
    names = " ".join(i.name for i in sizing.items)
    for fragment in ("ARO nonprod eastus", "ARO prod eastus", "ARO prod westus", "worker licence",
                     "Event Hubs Premium", "Front Door", "Terraform agents", "month 1", "month 12",
                     "Key Vault", "Log Analytics", "ACR Premium", "geo-replica"):
        assert fragment in names
    assert {e.name for e in sizing.exclusions} >= {"Azure OpenAI / Foundry model capacity", "API Management"}
    event_hub_pus = sum(i.count for i in sizing.items if i.name.startswith("Event Hubs"))
    assert event_hub_pus == 6


def test_small_sizing() -> None:
    sizing = ce.load_sizing(SMALL)
    assert sizing.totals == ("Month 1", "Month 12")
    assert sizing.items[0].quantity == 2190
    assert sizing.items[1].totals == ("Month 12",)
    assert sizing.items[0].totals == ("Month 1", "Month 12")


@pytest.mark.parametrize(
    ("raw", "fragment"),
    [
        (item(name=None), "name is missing"),
        (item(filter={}), "filter must be a non-empty table"),
        (item(filter={"serviceName": ""}), "filter must be a non-empty table"),
        (item(count=0), "must be positive"),
        (item(units_each=True), "units_each is missing or not"),
        (item(unit=1), "unit is missing"),
        (item(totals=["Year 2"]), "must be a non-empty subset"),
        (item(totals=[]), "must be a non-empty subset"),
    ],
)
def test_parse_item_errors(raw: dict[str, Any], fragment: str) -> None:
    with pytest.raises(ce.SizingError, match=fragment):
        ce.parse_item(raw, 0, ("Monthly",))


@pytest.mark.parametrize(
    ("text", "fragment"),
    [
        ("not = [valid", "not valid TOML"),
        ("[estimate]\n", "no \\[\\[item\\]\\] entries"),
        ('[[item]]\nname="a"\ncount=1\nunits_each=1\nunit="u"\nfilter={a="b"}\n[[excluded]]\nname="x"\n',
         "excluded\\[0\\]: reason"),
    ],
)
def test_load_sizing_errors(tmp_path: Path, text: str, fragment: str) -> None:
    path = tmp_path / "s.toml"
    path.write_text(text)
    with pytest.raises(ce.SizingError, match=fragment):
        ce.load_sizing(path)


def test_load_sizing_missing_file(tmp_path: Path) -> None:
    with pytest.raises(ce.SizingError, match="cannot read"):
        ce.load_sizing(tmp_path / "missing.toml")


# --- URL building -----------------------------------------------------------


def test_build_filter_adds_consumption_and_escapes_quotes() -> None:
    assert ce.build_filter({"productName": "O'Brien"}) == (
        "priceType eq 'Consumption' and productName eq 'O''Brien'"
    )


def test_build_filter_keeps_explicit_price_type() -> None:
    assert ce.build_filter({"priceType": "Reservation"}) == "priceType eq 'Reservation'"


def test_build_url_round_trips() -> None:
    url = ce.build_url({"serviceName": "Event Hubs"}, "EUR")
    assert url.startswith(ce.API_URL + "?")
    query = parse_qs(urlsplit(url).query)
    assert query["$filter"] == ["priceType eq 'Consumption' and serviceName eq 'Event Hubs'"]
    assert query["currencyCode"] == ["EUR"]


# --- fetching ---------------------------------------------------------------


def test_fetch_all_follows_next_page_link() -> None:
    pages = {
        "u1": {"Items": [{"a": 1}], "NextPageLink": "u2"},
        "u2": {"Items": [{"a": 2}], "NextPageLink": None},
    }
    assert ce.fetch_all("u1", pages.__getitem__) == [{"a": 1}, {"a": 2}]


def test_fetch_all_page_limit() -> None:
    with pytest.raises(ce.PriceApiError, match="more than 2 pages"):
        ce.fetch_all("u", lambda url: {"Items": [], "NextPageLink": "u"}, max_pages=2)


def test_fetch_all_rejects_bad_response() -> None:
    with pytest.raises(ce.PriceApiError, match="no Items list"):
        ce.fetch_all("u", lambda url: {"error": "x"})


def test_cached_calls_once() -> None:
    calls: list[str] = []
    fetch = ce.cached(lambda url: calls.append(url) or {"Items": []})
    fetch("a")
    fetch("a")
    fetch("b")
    assert calls == ["a", "b"]


class FakeResponse(io.BytesIO):
    def __enter__(self) -> "FakeResponse":
        return self

    def __exit__(self, *args: Any) -> None:
        self.close()


def http_error(code: int) -> urllib.error.HTTPError:
    return urllib.error.HTTPError("u", code, "err", {}, None)  # type: ignore[arg-type]


def opener_from(effects: list[Any]) -> Any:
    def opener(request: Any, timeout: float) -> FakeResponse:
        assert request.get_header("User-agent") == ce.USER_AGENT
        effect = effects.pop(0)
        if isinstance(effect, BaseException):
            raise effect
        return FakeResponse(effect)

    return opener


def test_http_get_json_retries_throttling() -> None:
    sleeps: list[float] = []
    opener = opener_from([http_error(429), urllib.error.URLError("reset"), b'{"Items": []}'])
    assert ce.http_get_json("https://prices.example.invalid/x", sleep=sleeps.append, opener=opener) == {"Items": []}
    assert sleeps == [1.0, 2.0]


def test_http_get_json_does_not_retry_client_error() -> None:
    sleeps: list[float] = []
    with pytest.raises(ce.PriceApiError, match="HTTP 400"):
        ce.http_get_json("https://prices.example.invalid/x", sleep=sleeps.append, opener=opener_from([http_error(400)]))
    assert sleeps == []


def test_http_get_json_gives_up() -> None:
    opener = opener_from([http_error(503)] * 3)
    with pytest.raises(ce.PriceApiError, match="HTTP 503"):
        ce.http_get_json("https://prices.example.invalid/x", attempts=3, sleep=lambda s: None, opener=opener)


def test_http_get_json_non_json() -> None:
    with pytest.raises(ce.PriceApiError, match="non-JSON"):
        ce.http_get_json("https://prices.example.invalid/x", opener=opener_from([b"<html>"]))


# --- pricing ----------------------------------------------------------------


def test_select_meter_not_found() -> None:
    assert ce.select_meter([], "1 GB") == ([], "not found")


def test_select_meter_ambiguous() -> None:
    tiers, problem = ce.select_meter([tier(1, meter="a"), tier(2, meter="b")], "1 GB")
    assert tiers == [] and problem is not None and problem.startswith("ambiguous: 2 meters")


def test_select_meter_unit_mismatch() -> None:
    _, problem = ce.select_meter([tier(1, unit="1 Hour")], "1 GB")
    assert problem == "unit mismatch: API bills per '1 Hour', sizing says '1 GB'"


def test_select_meter_sorts_tiers() -> None:
    tiers, problem = ce.select_meter([tier(0.5, 100), tier(1.0, 0)], "1 GB")
    assert problem is None and [t["retailPrice"] for t in tiers] == [1.0, 0.5]


@pytest.mark.parametrize(
    ("quantity", "expected"),
    [(0, 0.0), (3, 0.0), (5, 0.0), (15, 23.0), (912.5, (912.5 - 5) * 2.3)],
)
def test_tiered_cost_free_first_tier(quantity: float, expected: float) -> None:
    tiers = [tier(0.0, 0), tier(2.3, 5)]
    assert ce.tiered_cost(tiers, quantity) == pytest.approx(expected)


def test_tiered_cost_graduated() -> None:
    tiers = [tier(0.0468, 0), tier(0.0442, 51200), tier(0.0423, 512000)]
    assert ce.tiered_cost(tiers, 60000) == pytest.approx(51200 * 0.0468 + 8800 * 0.0442)


def test_price_line_single_and_tiered() -> None:
    sizing = ce.load_sizing(SMALL)
    fetch = fixture_fetcher()
    vm = ce.price_line(sizing.items[0], fetch, "USD")
    assert vm.monthly == pytest.approx(2190 * 0.192) and vm.unit_price == "0.192 / 1 Hour"
    storage = ce.price_line(sizing.items[1], fetch, "USD")
    assert "effective (tiered)" in storage.unit_price
    missing = ce.price_line(sizing.items[2], fetch, "USD")
    assert missing.monthly is None and missing.unit_price == "not found"


def test_price_line_unit_mismatch_is_error() -> None:
    line_item = ce.parse_item(item(unit="1 Day"), 0, ("Monthly",))
    line = ce.price_line(line_item, lambda url: {"Items": [tier(1.0, unit="1 Hour")]}, "USD")
    assert line.unit_price == "error" and line.problem and "unit mismatch" in line.problem


# --- formatting -------------------------------------------------------------


@pytest.mark.parametrize(
    ("value", "text"), [(0.384, "0.384"), (330.0, "330.00"), (1.6666, "1.6666"), (0.03, "0.03"), (2.28741, "2.2874")]
)
def test_unit_amount(value: float, text: str) -> None:
    assert ce.unit_amount(value) == text


def test_render_markdown() -> None:
    sizing = ce.load_sizing(SMALL)
    lines = [ce.price_line(i, fixture_fetcher(), "USD") for i in sizing.items]
    text = ce.render_markdown(sizing, lines, TODAY, "x.toml")
    vm_cost = 2190 * 0.192
    storage_cost = 51200 * 0.0468 + 8800 * 0.0442
    assert "Generated 2026-11-29" in text
    assert "estimate at list price, before discounts" in text
    assert "| VM \\| eastus |" in text
    assert f"| **Total, Month 1** | | | **{vm_cost:,.2f}** | |" in text
    assert f"| **Total, Month 12** | | | **{vm_cost + storage_cost:,.2f}** | |" in text
    assert "Counted in: Month 12" in text
    assert "Price not found" in text and "no price was found: Missing meter" in text
    assert "| Azure OpenAI | Token volume unknown. |" in text
    assert "- Test assumption." in text


# --- main -------------------------------------------------------------------


def test_main_writes_file(tmp_path: Path, capsys: pytest.CaptureFixture[str]) -> None:
    out = tmp_path / "estimate.md"
    calls: list[str] = []
    code = ce.main(["--sizing", str(SMALL), "--out", str(out)], fetcher=fixture_fetcher(calls), today=TODAY)
    assert code == 0
    assert out.read_text().startswith("# AI Platform cost estimate")
    captured = capsys.readouterr()
    assert "Wrote" in captured.out
    assert "warning: Missing meter: price not found" in captured.err
    assert len(calls) == 3


def test_main_stdout(capsys: pytest.CaptureFixture[str]) -> None:
    assert ce.main(["--sizing", str(SMALL)], fetcher=fixture_fetcher(), today=TODAY) == 0
    assert "| Line | Quantity |" in capsys.readouterr().out


def test_main_default_sizing_label(capsys: pytest.CaptureFixture[str]) -> None:
    def fetch(url: str) -> Mapping[str, Any]:
        return {"Items": [tier(1.0, unit="1 Hour")]}

    assert ce.main([], fetcher=fetch, today=TODAY) == 0
    assert "--sizing scripts/m0/sizing.toml" in capsys.readouterr().out


def test_main_sizing_error(tmp_path: Path, capsys: pytest.CaptureFixture[str]) -> None:
    assert ce.main(["--sizing", str(tmp_path / "none.toml")], fetcher=fixture_fetcher()) == 2
    assert "sizing error" in capsys.readouterr().err


def test_main_api_error(capsys: pytest.CaptureFixture[str]) -> None:
    def broken(url: str) -> Mapping[str, Any]:
        raise ce.PriceApiError("price API request failed (HTTP 503)")

    assert ce.main(["--sizing", str(SMALL)], fetcher=broken) == 1
    assert "HTTP 503" in capsys.readouterr().err


def test_main_write_error(tmp_path: Path) -> None:
    out = tmp_path / "no-dir" / "x.md"
    assert ce.main(["--sizing", str(SMALL), "--out", str(out)], fetcher=fixture_fetcher(), today=TODAY) == 2
