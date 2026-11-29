# AI Platform cost estimate

Generated 2026-11-29 from the Azure Retail Prices API. Amounts in USD.

**This is an estimate at list price, before discounts.** It uses public retail
pay-as-you-go prices, with no enterprise agreement, reservation, savings plan or
Azure Hybrid Benefit applied. Quantities are planning assumptions (plan sections
5.1 and 13), not measurements, and some costs are left out (see Excluded).

| Line | Quantity | Unit price | Monthly USD | Note |
|---|---:|---:|---:|---|
| AKS nonprod eastus: control plane | 730 x 1 Hour | 0.10 / 1 Hour | 73.00 | Standard tier (uptime SLA) |
| AKS nonprod eastus: system pool VMs | 2,190 x 1 Hour | 0.192 / 1 Hour | 420.48 | 3 x Standard_D4s_v5, Linux, autoscaler minimum |
| AKS nonprod eastus: user pool VMs | 2,190 x 1 Hour | 0.192 / 1 Hour | 420.48 | 3 x Standard_D4s_v5, Linux, autoscaler minimum. UAT node pool (plan 9.3) not included |
| AKS prod eastus: control plane | 730 x 1 Hour | 0.10 / 1 Hour | 73.00 | Standard tier (uptime SLA) |
| AKS prod eastus: system pool VMs | 2,190 x 1 Hour | 0.192 / 1 Hour | 420.48 | 3 x Standard_D4s_v5, Linux, autoscaler minimum |
| AKS prod eastus: user pool VMs | 2,190 x 1 Hour | 0.192 / 1 Hour | 420.48 | 3 x Standard_D4s_v5, Linux, autoscaler minimum. Autoscaling above 3 not included |
| AKS prod westus: control plane | 730 x 1 Hour | 0.10 / 1 Hour | 73.00 | Standard tier (uptime SLA) |
| AKS prod westus: system pool VMs | 2,190 x 1 Hour | 0.224 / 1 Hour | 490.56 | 3 x Standard_D4s_v5, Linux, autoscaler minimum |
| AKS prod westus: user pool VMs | 2,190 x 1 Hour | 0.224 / 1 Hour | 490.56 | 3 x Standard_D4s_v5, Linux, autoscaler minimum. Autoscaling above 3 not included |
| Event Hubs Premium: DEV | 730 x 1 Hour | 1.027 / 1 Hour | 749.71 | 1 processing unit, eastus |
| Event Hubs Premium: UAT | 730 x 1 Hour | 1.027 / 1 Hour | 749.71 | 1 processing unit, eastus. Raised to 2 during the M6 load test |
| Event Hubs Premium: prod eastus | 1,460 x 1 Hour | 1.027 / 1 Hour | 1,499.42 | 2 processing units (plan 5.2) |
| Event Hubs Premium: prod westus | 1,460 x 1 Hour | 1.336 / 1 Hour | 1,950.56 | 2 processing units |
| Front Door Premium: base fee | 2 x 1/Month | 330.00 / 1/Month | 660.00 | 2 profiles (nonprod, prod), price zone 1. Requests and data transfer not included |
| Terraform agents: nonprod eastus | 1,460 x 1 Hour | 0.096 / 1 Hour | 140.16 | 2 x Standard_D2s_v5 (plan and apply pools). OS disks not included |
| Terraform agents: prod eastus | 1,460 x 1 Hour | 0.096 / 1 Hour | 140.16 | 2 x Standard_D2s_v5. OS disks not included |
| Terraform agents: prod westus | 1,460 x 1 Hour | 0.112 / 1 Hour | 163.52 | 2 x Standard_D2s_v5. OS disks not included |
| Evidence storage GZRS hot: month 1 | 304 x 1 GB/Month | 0.0468 / 1 GB/Month effective (tiered) | 14.23 | Average stored in month 1 at 20 GB/day. Priced at eastus; West US has no zones, so GZRS is not offered there. Transactions not included. Counted in: Month 1 |
| Evidence storage GZRS hot: month 12 | 6,996 x 1 GB/Month | 0.0468 / 1 GB/Month effective (tiered) | 327.41 | Average stored in month 12 at 20 GB/day, nothing tiered down. Counted in: Month 12 |
| Key Vault operations | 700 x 10K | 0.03 / 10K | 21.00 | 4 Standard vaults x 1.75M operations. No per-vault fee |
| Log Analytics ingestion | 912.50 x 1 GB | 2.2874 / 1 GB effective (tiered) | 2,087.25 | Assumed 30 GB/day, Analytics tier; first 5 GB a month free. See assumptions |
| ACR Premium registries | 60.83 x 1/Day | 1.6666 / 1/Day | 101.38 | 1 nonprod + 1 prod registry, eastus. Storage above the included 500 GB not included |
| ACR Premium geo-replica | 30.42 x 1/Day | 1.6666 / 1/Day | 50.69 | Production registry replicated to westus |
| **Total, Month 1** | | | **11,209.83** | |
| **Total, Month 12** | | | **11,523.02** | |

## Assumptions

- Every resource runs all month (730 hours). No reservations, savings plans or Azure Hybrid Benefit.
- AKS starting shape per cluster: Standard tier control plane (uptime SLA), system pool 3 x Standard_D4s_v5 and user pool 3 x Standard_D4s_v5 (Linux), at the autoscaler minimum. No licence fee.
- Three clusters: nonprod East US (DEV and UAT share it), production East US, production West US warm standby at full size.
- Evidence grows 20 GB a day (upper end of plan section 5.1, before compression) and stays in the hot tier. Month N is billed on the average stored that month: month 1 about 304 GB, month 12 about 6,996 GB. Lifecycle moves to cool and archive would lower this.
- Log Analytics: 30 GB a day in total (about 8 GB a day per AKS cluster for platform and audit logs, about 6 GB a day of APIM, Front Door, Event Hubs and Key Vault diagnostics), Analytics tier, default retention. Zero if the SOC workspace carries it (open input, plan section 13).
- Key Vault: four Standard vaults (DEV, UAT, production East US and West US), about 1.75 million operations each a month (10 gateway replicas x 20 secrets x a refresh every 5 minutes).

## Excluded

| Item | Reason |
|---|---|
| Azure OpenAI / Foundry model capacity | Depends on approved models, regions, quotas and enterprise app token volume, all open inputs (plan section 13). Price pay-as-you-go tokens or provisioned throughput units once LLM tokens per minute are known. |
| API Management | The shared instances belong to and are paid by the APIM owner. A dedicated production instance is decided at G1; add its tier and units then. |
| Usage-based and small items | Front Door requests, data transfer and WAF; storage transactions; private endpoints; managed OS and node disks; egress IPs and bandwidth; Application Insights; Defender for Cloud. Add once the resource list and traffic are measured. |
| First-party transcript ingest | Volume for 60,000 users is sized at G7 and likely exceeds MCP evidence (plan section 5.1). |

## Regenerate

```bash
python3 scripts/m0/cost_estimate.py --sizing scripts/m0/sizing.toml --out docs/cost-estimate.md
```
