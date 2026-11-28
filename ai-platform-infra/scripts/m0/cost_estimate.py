#!/usr/bin/env python3
"""Monthly cost estimate for the AI Platform at Azure list price (plan section 13).

Reads line items from sizing.toml, looks up each one in the public Azure Retail
Prices API (no authentication) and writes a markdown table with totals.

Exit codes: 0 estimate written (lines whose meter was not found are kept, marked
"not found" and left out of the totals), 1 price API failure, 2 usage or sizing error.
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import sys
import time
import tomllib
import urllib.error
import urllib.request
from collections.abc import Callable, Mapping, Sequence
from dataclasses import dataclass
from pathlib import Path
from typing import Any
from urllib.parse import quote, urlencode

EXIT_OK = 0
EXIT_API = 1
EXIT_USAGE = 2

API_URL = "https://prices.azure.com/api/retail/prices"
DEFAULT_SIZING = Path(__file__).with_name("sizing.toml")
HTTP_TIMEOUT_SECONDS = 30.0
HTTP_ATTEMPTS = 4
RETRY_STATUSES = frozenset({429, 500, 502, 503, 504})
MAX_PAGES = 20
USER_AGENT = "ai-platform-cost-estimate/1.0"

Fetcher = Callable[[str], Mapping[str, Any]]


class SizingError(Exception):
    """sizing.toml is missing or malformed."""


class PriceApiError(Exception):
    """The price API could not be reached or returned something unusable."""


@dataclass(frozen=True)
class LineItem:
    name: str
    filter: Mapping[str, str]
    count: float
    units_each: float
    unit: str
    note: str
    totals: tuple[str, ...]

    @property
    def quantity(self) -> float:
        return self.count * self.units_each


@dataclass(frozen=True)
class Exclusion:
    name: str
    reason: str


@dataclass(frozen=True)
class Sizing:
    currency: str
    totals: tuple[str, ...]
    assumptions: tuple[str, ...]
    items: tuple[LineItem, ...]
    exclusions: tuple[Exclusion, ...]


@dataclass(frozen=True)
class PricedLine:
    item: LineItem
    monthly: float | None
    unit_price: str
    problem: str | None = None


# ---------------------------------------------------------------------------
# Sizing file
# ---------------------------------------------------------------------------


def _require(table: Mapping[str, Any], key: str, kind: type | tuple[type, ...], where: str) -> Any:
    value = table.get(key)
    if not isinstance(value, kind) or isinstance(value, bool):
        raise SizingError(f"{where}: {key} is missing or not a {getattr(kind, '__name__', kind)}")
    return value


def parse_item(raw: Mapping[str, Any], index: int, all_totals: tuple[str, ...]) -> LineItem:
    where = f"item[{index}]"
    name = _require(raw, "name", str, where)
    where = f"item[{index}] {name!r}"
    flt = _require(raw, "filter", dict, where)
    if not flt or not all(isinstance(v, str) and v for v in flt.values()):
        raise SizingError(f"{where}: filter must be a non-empty table of non-empty strings")
    count = _require(raw, "count", (int, float), where)
    units_each = _require(raw, "units_each", (int, float), where)
    if count <= 0 or units_each <= 0:
        raise SizingError(f"{where}: count and units_each must be positive")
    totals = tuple(raw.get("totals", all_totals))
    unknown = [t for t in totals if t not in all_totals]
    if unknown or not totals:
        raise SizingError(f"{where}: totals {list(totals)} must be a non-empty subset of {list(all_totals)}")
    return LineItem(
        name=name,
        filter=dict(flt),
        count=float(count),
        units_each=float(units_each),
        unit=_require(raw, "unit", str, where),
        note=str(raw.get("note", "")),
        totals=totals,
    )


def load_sizing(path: Path) -> Sizing:
    try:
        data = tomllib.loads(path.read_text(encoding="utf-8"))
    except OSError as exc:
        raise SizingError(f"cannot read {path}: {exc.strerror}") from exc
    except tomllib.TOMLDecodeError as exc:
        raise SizingError(f"{path} is not valid TOML: {exc}") from exc
    estimate = data.get("estimate", {})
    totals = tuple(estimate.get("totals", ["Monthly"]))
    items = tuple(parse_item(raw, i, totals) for i, raw in enumerate(data.get("item", [])))
    if not items:
        raise SizingError(f"{path} has no [[item]] entries")
    exclusions = tuple(
        Exclusion(_require(e, "name", str, f"excluded[{i}]"), _require(e, "reason", str, f"excluded[{i}]"))
        for i, e in enumerate(data.get("excluded", []))
    )
    return Sizing(
        currency=str(estimate.get("currency", "USD")),
        totals=totals,
        assumptions=tuple(str(a) for a in estimate.get("assumptions", [])),
        items=items,
        exclusions=exclusions,
    )


# ---------------------------------------------------------------------------
# Price API
# ---------------------------------------------------------------------------


def build_filter(fields: Mapping[str, str]) -> str:
    """OData $filter of exact matches. Consumption prices unless told otherwise."""
    merged = {"priceType": "Consumption", **fields}
    return " and ".join(f"{k} eq '{v.replace(chr(39), chr(39) * 2)}'" for k, v in merged.items())


def build_url(fields: Mapping[str, str], currency: str) -> str:
    query = urlencode({"currencyCode": currency, "$filter": build_filter(fields)}, quote_via=quote)
    return f"{API_URL}?{query}"


def http_get_json(
    url: str,
    timeout: float = HTTP_TIMEOUT_SECONDS,
    attempts: int = HTTP_ATTEMPTS,
    sleep: Callable[[float], None] = time.sleep,
    opener: Callable[..., Any] = urllib.request.urlopen,
) -> Mapping[str, Any]:
    """GET JSON, retrying throttling and server errors with backoff."""
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT, "Accept": "application/json"})
    last_error = "no attempt made"
    for attempt in range(attempts):
        try:
            with opener(request, timeout=timeout) as response:
                return json.loads(response.read().decode("utf-8"))
        except urllib.error.HTTPError as exc:
            last_error = f"HTTP {exc.code}"
            if exc.code not in RETRY_STATUSES:
                break
        except (urllib.error.URLError, TimeoutError) as exc:
            last_error = str(getattr(exc, "reason", exc))
        except json.JSONDecodeError as exc:
            raise PriceApiError(f"price API returned non-JSON for {url}: {exc}") from exc
        if attempt + 1 < attempts:
            sleep(2.0**attempt)
    raise PriceApiError(f"price API request failed ({last_error}): {url}")


def fetch_all(url: str, fetcher: Fetcher, max_pages: int = MAX_PAGES) -> list[dict[str, Any]]:
    """Fetch every page by following NextPageLink."""
    items: list[dict[str, Any]] = []
    next_url: str | None = url
    for _ in range(max_pages):
        if not next_url:
            return items
        page = fetcher(next_url)
        page_items = page.get("Items")
        if not isinstance(page_items, list):
            raise PriceApiError(f"price API response has no Items list: {next_url}")
        items.extend(page_items)
        next_url = page.get("NextPageLink")
    if next_url:
        raise PriceApiError(f"more than {max_pages} pages for {url}; narrow the filter")
    return items


def cached(fetcher: Fetcher) -> Fetcher:
    """Wrap a fetcher so repeated URLs in one run hit the API once."""
    store: dict[str, Mapping[str, Any]] = {}

    def fetch(url: str) -> Mapping[str, Any]:
        if url not in store:
            store[url] = fetcher(url)
        return store[url]

    return fetch


# ---------------------------------------------------------------------------
# Pricing
# ---------------------------------------------------------------------------


def select_meter(items: Sequence[Mapping[str, Any]], unit: str) -> tuple[list[Mapping[str, Any]], str | None]:
    """Return the tiers of the one matching meter, or a problem description."""
    meters: dict[str, list[Mapping[str, Any]]] = {}
    for item in items:
        meters.setdefault(str(item.get("meterId")), []).append(item)
    if not meters:
        return [], "not found"
    if len(meters) > 1:
        names = sorted({f"{i.get('productName')} / {i.get('meterName')}" for i in items})
        return [], f"ambiguous: {len(meters)} meters ({'; '.join(names)})"
    tiers = sorted(next(iter(meters.values())), key=lambda i: float(i.get("tierMinimumUnits", 0)))
    api_unit = tiers[0].get("unitOfMeasure")
    if api_unit != unit:
        return [], f"unit mismatch: API bills per {api_unit!r}, sizing says {unit!r}"
    return tiers, None


def tiered_cost(tiers: Sequence[Mapping[str, Any]], quantity: float) -> float:
    """Graduated pricing: each tier's price applies to the units inside that tier."""
    total = 0.0
    for index, tier in enumerate(tiers):
        start = float(tier.get("tierMinimumUnits", 0))
        end = float(tiers[index + 1]["tierMinimumUnits"]) if index + 1 < len(tiers) else float("inf")
        if quantity <= start:
            break
        total += (min(quantity, end) - start) * float(tier["retailPrice"])
    return total


def price_line(item: LineItem, fetcher: Fetcher, currency: str) -> PricedLine:
    items = fetch_all(build_url(item.filter, currency), fetcher)
    tiers, problem = select_meter(items, item.unit)
    if problem:
        return PricedLine(item, None, "not found" if problem == "not found" else "error", problem)
    monthly = tiered_cost(tiers, item.quantity)
    if len(tiers) == 1:
        unit_price = f"{unit_amount(float(tiers[0]['retailPrice']))} / {item.unit}"
    else:
        unit_price = f"{unit_amount(monthly / item.quantity)} / {item.unit} effective (tiered)"
    return PricedLine(item, monthly, unit_price)


def compute_totals(sizing: Sizing, lines: Sequence[PricedLine]) -> dict[str, float]:
    return {
        name: sum(line.monthly for line in lines if line.monthly is not None and name in line.item.totals)
        for name in sizing.totals
    }


# ---------------------------------------------------------------------------
# Markdown
# ---------------------------------------------------------------------------


def amount(value: float) -> str:
    """Monthly amounts: two decimals, thousands separators."""
    return f"{value:,.2f}"


def unit_amount(value: float) -> str:
    """Unit prices: up to four decimals, at least two."""
    text = f"{value:,.4f}".rstrip("0")
    return text if len(text.split(".")[1]) >= 2 else f"{value:,.2f}"


def number(value: float) -> str:
    return f"{value:,.0f}" if value == int(value) else f"{value:,.2f}"


def cell(text: str) -> str:
    return text.replace("|", "\\|").replace("\n", " ")


def line_row(line: PricedLine, all_totals: tuple[str, ...]) -> str:
    item = line.item
    note = item.note
    if set(item.totals) != set(all_totals):
        note = f"{note}. Counted in: {', '.join(item.totals)}"
    if line.problem:
        note = f"{note}. Price {line.problem}"
    monthly = "n/a" if line.monthly is None else amount(line.monthly)
    quantity = f"{number(item.quantity)} x {item.unit}"
    return f"| {cell(item.name)} | {quantity} | {cell(line.unit_price)} | {monthly} | {cell(note)} |"


def render_markdown(sizing: Sizing, lines: Sequence[PricedLine], today: dt.date, source: str) -> str:
    totals = compute_totals(sizing, lines)
    unpriced = [line.item.name for line in lines if line.monthly is None]
    out = [
        "# AI Platform cost estimate",
        "",
        f"Generated {today.isoformat()} from the Azure Retail Prices API. Amounts in {sizing.currency}.",
        "",
        "**This is an estimate at list price, before discounts.** It uses public retail",
        "pay-as-you-go prices, with no enterprise agreement, reservation, savings plan or",
        "Azure Hybrid Benefit applied. Quantities are planning assumptions (plan sections",
        "5.1 and 13), not measurements, and some costs are left out (see Excluded).",
        "",
        f"| Line | Quantity | Unit price | Monthly {sizing.currency} | Note |",
        "|---|---:|---:|---:|---|",
        *[line_row(line, sizing.totals) for line in lines],
        *[f"| **Total, {name}** | | | **{amount(value)}** | |" for name, value in totals.items()],
        "",
    ]
    if unpriced:
        out += [f"Not in the totals because no price was found: {', '.join(unpriced)}.", ""]
    out += ["## Assumptions", "", *[f"- {a}" for a in sizing.assumptions], ""]
    out += ["## Excluded", "", "| Item | Reason |", "|---|---|"]
    out += [f"| {cell(e.name)} | {cell(e.reason)} |" for e in sizing.exclusions]
    out += [
        "",
        "## Regenerate",
        "",
        "```bash",
        f"python3 scripts/m0/cost_estimate.py --sizing {source} --out docs/cost-estimate.md",
        "```",
        "",
    ]
    return "\n".join(out)


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------


def parse_args(argv: Sequence[str] | None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0])
    parser.add_argument("--sizing", type=Path, default=DEFAULT_SIZING, help="sizing TOML file")
    parser.add_argument("--out", type=Path, help="write markdown here instead of stdout")
    return parser.parse_args(argv)


def run(args: argparse.Namespace, fetcher: Fetcher, today: dt.date) -> int:
    sizing = load_sizing(args.sizing)
    fetch = cached(fetcher)
    lines = [price_line(item, fetch, sizing.currency) for item in sizing.items]
    for line in lines:
        if line.problem:
            print(f"cost_estimate: warning: {line.item.name}: price {line.problem}", file=sys.stderr)
    source = args.sizing.as_posix() if args.sizing != DEFAULT_SIZING else "scripts/m0/sizing.toml"
    markdown = render_markdown(sizing, lines, today, source)
    if args.out:
        args.out.write_text(markdown, encoding="utf-8")
        print(f"Wrote {args.out}")
    else:
        print(markdown, end="")
    return EXIT_OK


def main(
    argv: Sequence[str] | None = None,
    fetcher: Fetcher = http_get_json,
    today: dt.date | None = None,
) -> int:
    args = parse_args(argv)
    try:
        return run(args, fetcher, today or dt.date.today())
    except SizingError as exc:
        print(f"cost_estimate: sizing error: {exc}", file=sys.stderr)
        return EXIT_USAGE
    except OSError as exc:
        print(f"cost_estimate: cannot write {args.out}: {exc.strerror}", file=sys.stderr)
        return EXIT_USAGE
    except PriceApiError as exc:
        print(f"cost_estimate: {exc}", file=sys.stderr)
        return EXIT_API


if __name__ == "__main__":
    sys.exit(main())
