# M0 scripts

Read-only tools for milestone M0 (plan section 11).

## inventory.sh

Collects the Azure facts gates G1, G2, G5 and G8 need: resource provider and feature registration, agent VM SKU availability and compute quota per region, ARO versions, model availability, APIM and hub VNet details, private DNS zones and the tenant's consent policy. Every `az` call goes through a guard that refuses anything other than a read.

```bash
NONPROD_SUBSCRIPTION_ID=... PROD_SUBSCRIPTION_ID=... scripts/m0/inventory.sh
```

Optional: `APIM_IDS`, `HUB_VNET_IDS`, `DNS_SUBSCRIPTION_ID`, `REGIONS` (default `eastus westus westus3`), `AGENT_SKU` (default `Standard_D2s_v5`), `OUT_DIR`. Output goes to `.m0-inventory/<timestamp>/`, which is git-ignored because it holds tenant details. Copy the answers into `docs/m0-gates.md` and the tfvars. Needs `az` signed in with Reader access.

## cost_estimate.py

Monthly cost estimate at list price, from the public Azure Retail Prices API (no sign-in). Line items, quantities and assumptions live in `sizing.toml`; edit that file, not the script. Each item's `filter` must select exactly one meter, and its `unit` must equal the meter's unit of measure. Tiered meters are priced per tier. Standard library only.

```bash
python3 scripts/m0/cost_estimate.py --out docs/cost-estimate.md   # uses scripts/m0/sizing.toml
python3 scripts/m0/cost_estimate.py --sizing other.toml            # print to stdout
```

A line whose meter is not found, is ambiguous or has a different unit is kept with its price marked, left out of the totals and reported on stderr.

| Code | Meaning |
|---|---|
| 0 | Estimate written |
| 1 | Price API unreachable or returned an unusable response (after retries) |
| 2 | Usage error, bad `sizing.toml`, or output not writable |

## Tests

`cost_estimate.py` tests run offline against fixtures. `inventory.sh` has no automated tests.

```bash
scripts/.venv/bin/pytest scripts/m0/tests --cov=scripts/m0
```
