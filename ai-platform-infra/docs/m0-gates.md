# M0 gate tracker

Gates are defined in plan §12. A gate closes when it has a written result or its fallback is chosen. Record evidence as a file in `.m0-inventory/` or a ticket reference; do not paste tenant IDs here.

| Gate | Question in short | Owner | Evidence | Blocks | Status |
|---|---|---|---|---|---|
| G1 | APIM tier, network mode, headroom, shared or dedicated | APIM owner | `apim-*.json`: `sku`, `vnetType`, `platformVersion` | `gateway`, `edge` | Open |
| G2 | Terraform can create the private AKS cluster: central private DNS zone, UDR egress through the firewall, FIPS and host-encrypted zonal pools, Entra-only access, workload identity | Platform, Network | Throwaway cluster plan and apply log through the pipeline identities; `*-aks-versions.json`; network team's DNS role grant | `cluster` | Open. `modules/aks_cluster` validates against azurerm 5.15 with mocked providers; a real apply is still required |
| G3 | App role assignment without tenant-wide escalation | Identity | Written decision | `onboarding` (needed by M2) | Open |
| G4 | Capture and gateway writes into an immutable container | Platform | DEV test log | `core` audit settings | Open |
| G5 | CIDRs, hub, firewall next hop, DNS zones, private paths | Network | `hub-*.json`, `private-dns-zones.json`, approved CIDR request | `bootstrap`, `landing` | Open |
| G6 | Approval for agent pools and bootstrap operator | Platform, Jenkins | Change approval | `bootstrap` | Open |
| G7 | Claude Code helper and connector sign-in against Entra | Platform, Identity | Spike result ([spike/m0-signin](../spike/m0-signin)) | Identifier URI in `gateway`, `edge`; per-server paths (D14) | Open. Spike research: Entra likely needs each MCP server's full URL as an identifier URI, which conflicts with one path per server; test matrix rows decide it |
| G8 | West US: AKS, model quota, no zones, RTO/RPO | Platform, Risk | `westus-*.json`, `westus3-*.json` | Production regional roots | Open |
| G9 | Varonis rate limit and response time | Vendor management | Vendor commitment | UAT | Open |

## Bootstrap prerequisites

These must be true before the first `bootstrap` apply. The inventory script checks the first three.

| Prerequisite | Checked by |
|---|---|
| Resource providers registered in both subscriptions | `*-provider-*.json` |
| `EncryptionAtHost` feature registered, or `agents.encryption_at_host_enabled = false` | `*-feature-encryption-at-host.json` |
| Agent VM size available in each region and zone, with quota | `*-agent-sku.json`, `*-compute-quota.json` |
| Ubuntu 24.04 image available, or a golden image ID supplied | `*-ubuntu-image.json` |
| Operations VNet CIDRs and firewall next hop approved (G5) | Network ticket |
| Firewall allow-list for the agents (see `external_grants_required` output) | Network ticket |
| PIM-eligible bootstrap admin group exists | Identity ticket |
| Operator holds Owner, or Contributor plus Role Based Access Control Administrator, on the zone subscription | PIM role |

## Other M0 deliverables

| Item | Status |
|---|---|
| Inventory run against both subscriptions | Not run |
| Sign-in spike with a stub MCP server (G7) | Built and unit-tested; awaiting a run against Entra |
| Cost estimate (plan §13) | First estimate: [cost-estimate.md](cost-estimate.md) |
