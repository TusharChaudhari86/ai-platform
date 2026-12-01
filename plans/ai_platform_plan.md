# AI Platform | Terraform Plan

**Revision:** 4.0 · DEV first, built in stages; supersedes 3.5 (kept on branch `feat/aks`)
**Status:** All 16 stages applied in DEV (stage 10 as service endpoints). LLM and MCP paths verified end to end with a user token and an onboarded app's token.
**Scope:** Terraform for Azure resources, Entra objects and APIM configuration, applied from a laptop into a non-production subscription. Service code, Helm, Argo CD, Jenkins and VDI client configuration are out of scope.

## 1. Goal

One governed entry point for every AI workload in the organisation. Application teams register their app in Entra ID and get authentication, quota, audit and policy from the platform instead of building them.

| Path | Traffic | Governed by |
|---|---|---|
| LLM | Apps and agents calling models | APIM policies, then Azure OpenAI |
| MCP | VDI developer tools and apps calling tools | APIM, then the `mcp-gateway` service on AKS |

This revision builds **DEV only**. Every stage is written so UAT and production reuse it with a different variable file and state key, not different code.

## 2. Decisions

Carried forward from revision 3.5 unless marked.

| # | Decision |
|---|---|
| D1 | LLM access goes through APIM AI gateway policies to Azure OpenAI. No custom LLM gateway. |
| D2 | Onboarding is a Git manifest; the pipeline grants access in Entra. |
| D3 | AKS, private API server, Entra-only access, Azure CNI Overlay with Cilium, workload identity. |
| D4 | **Changed.** The platform creates its own APIM instance in the shared resource group, instead of referencing one owned by another team. Tier is chosen at stage 8. |
| D5 | Two trust zones: **nonprod** (DEV, later UAT) and **prod**. Shared resources belong to one zone and are never shared with prod. |
| D6 | DEV is East US only. Production regions are decided when production is built. |
| D7 | Every MCP exchange is captured in full; the request is recorded before any check. |
| D8 | The MCP pipeline is one service, `mcp-gateway`: capture and kill switch, server access, policy, server credentials. |
| D9 | **Deferred.** Front Door with WAF for the Claude connector is not built in DEV. |
| D11 | **Changed.** Event Hubs tier is a variable: Standard in DEV, Premium in production. |
| D12 | On a Varonis timeout, read tools fail open and write tools fail closed; unclassified tools count as write. |
| D13 | Kill switch: two APIM named values (global flag, list of client IDs and server names). |
| D14 | One path per MCP server: `/ai/mcp/<server>`. |
| D15 | User tokens carry permissions in `scp` (`llm.invoke`, `mcp.invoke`), app tokens in `roles` (`LLM.Invoke.All`, `MCP.Invoke.All`). |
| D16 | **New.** Two resource groups per zone and region: one for the environment's own resources, one for resources shared across the zone's environments. |
| D17 | **New.** Every stage is its own Terraform root and state. Later stages find earlier resources by name, not by reading another state. |
| D18 | **New.** Each resource is first provisioned with secure defaults and no consumers (phase B), then connected and configured (phase C). A resource is never reachable before its access rules exist. |

## 3. Resource groups (D16)

| Group | DEV name | Holds | Reused by |
|---|---|---|---|
| Environment | `rg-aiplat-dev-eus` | Network, AKS, Key Vault, Event Hubs, evidence storage, Azure OpenAI, Application Insights, workload identities | DEV only. UAT gets `rg-aiplat-uat-eus` |
| Shared | `rg-aiplat-nonprod-shared-eus` | Terraform state, APIM, container registry, Log Analytics | DEV and later UAT. Production gets `rg-aiplat-prod-shared-eus` |

Entra objects (the platform API registration, app roles, groups) are tenant-wide and live in no resource group. They are created in stage 11 and named per environment.

## 4. Stages

Run in order. Each stage is a folder under `infra/stages/`, has its own README, a mocked `terraform test`, and is applied with the same commands.

### Phase A: foundation

| # | Stage | Group | Creates |
|---|---|---|---|
| 1 | `01-foundation` | both | Both resource groups; the Terraform state storage account and container; your access to it. Starts with local state, then migrates into the account it created |

### Phase B: provision (secure defaults, no consumers yet)

| # | Stage | Group | Creates | DEV sizing |
|---|---|---|---|---|
| 2 | `02-network` | env | VNet; subnets for AKS system pool, AKS user pool, private endpoints, APIM; NSG per subnet; optional route table to a firewall | /22 |
| 3 | `03-observability` | shared, env | Log Analytics workspace (shared); Application Insights per environment, stored in the workspace | 30-day retention, 100 MB daily cap |
| 4 | `04-registry` | shared | Container registry, no admin user, Entra only | Standard (public, no private endpoint); Premium in production |
| 5 | `05-key-vault` | env | Key Vault, RBAC only, public access off except your IP | Standard; 7-day recovery and purge protection off in DEV |
| 6 | `06-audit` | env | Event Hubs namespace and hubs; evidence storage account with `outbox` and `evidence` containers | Event Hubs Standard, 1 unit; storage LRS |
| 7 | `07-models` | env | Azure OpenAI account and model deployments, local keys off | `gpt-5-mini`, GlobalStandard, 1,000 tokens per minute |
| 8 | `08-apim` | shared | APIM instance with managed identity, in the APIM subnet | Developer, External mode |
| 9 | `09-aks` | env | Private AKS cluster and node pools | Free tier, one system pool of 1 `Standard_D2als_v6` node (scales to 2), no user pool, no Container Insights |

### Phase C: configure (connect resources, one at a time)

| # | Stage | Configures |
|---|---|---|
| 10 | `10-private-access` | **DEV:** service endpoints instead (free), added to stages 2, 5, 6, 7. **Production:** private endpoints and DNS for Key Vault, Event Hubs, storage, Azure OpenAI, and the registry when Premium |
| 11 | `11-entra` | Platform API app registration: scopes, app roles, VDI and connector clients |
| 12 | `12-identities` | Workload identity for `mcp-gateway`; APIM identity rights on Azure OpenAI and Event Hubs; immutability on `evidence`. Event Hubs Capture lives in stage 6 (off in DEV, USD 73 a month) |
| 13 | `13-apim-llm` | APIM LLM API: token validation, tiers, token limits, managed identity to the model, audit logger, kill-switch named values |
| 14 | `14-apim-mcp` | APIM MCP API, one per server; DEV tests it with an echo stand-in for `mcp-gateway` on AKS |
| 15 | `15-monitoring` | Diagnostic settings and alerts |
| 16 | `16-onboarding` | App manifests in `infra/onboarding/<env>/` and their Entra grants; DEV onboards a test fixture app |

Later, outside this revision: UAT (same stages, new variable files), Front Door (D9), Jenkins pipeline and pipeline identities, production.

## 5. Layout

```text
infra/
  modules/naming/              every name, from environment and location
  stages/NN-<name>/            one root per stage
  env/dev/common.tfvars        values every stage reads
  env/dev/backend.hcl          state account and container
  env/dev/NN-<name>.tfvars     values only one stage reads, when needed
```

Every stage is applied the same way:

```bash
cd infra/stages/NN-<name>
terraform init -backend-config=../../env/dev/backend.hcl -backend-config="key=dev/NN-<name>.tfstate"
terraform plan -var-file=../../env/dev/common.tfvars -out=tfplan
terraform apply tfplan
```

Production later adds `env/prod/` and runs the same folders.

## 6. Security defaults in every stage

- No shared keys or local accounts where Azure allows turning them off; Entra authentication only.
- Public network access off, except the state account, which allows only your IP while you work from a laptop.
- Managed identities and workload identity; no secrets in Terraform variables or state.
- Required tags on every resource group: `owner`, `env`, `data-class`, `cost-centre`.
- Diagnostics to the shared Log Analytics workspace (stage 15).

## 7. Inputs needed

| Needed by | Input |
|---|---|
| Stage 1 | Subscription ID, tenant ID, a 2–6 character organisation code for globally unique names, your public IP, cost centre |
| Stage 2 | Decided for DEV: `10.20.0.0/22`, no hub firewall (AKS egress uses its load balancer) |
| Stage 7 | Decided for DEV: `gpt-5-mini` `2025-08-07`, GlobalStandard, capacity 1 (no quota for `gpt-5.4-nano`) |
| Stage 8 | Decided for DEV: Developer in the VNet, External mode |
| Stage 9 | Decided for DEV: Kubernetes 1.36; you get Cluster Admin directly instead of through a group |
| Stage 11 | Decided for DEV: user consent allowed for low-risk apps (tenant default); admin consent granted to the VDI client; you are assigned directly, no groups |

## 8. Open from revision 3.5

Varonis rate limits and timeout (G9), Entra connector sign-in (G7) and Capture into immutable storage (G4) are still open. They are tested when their stage is applied in DEV: G4 at stage 12, G7 at stage 11, G9 when `mcp-gateway` runs.
