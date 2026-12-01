# AI Platform | Terraform Plan

**Revision:** 5.0 · modules, stacks and environments; supersedes 4.0 (the staged build, kept at tag `stages-final`)
**Status:** DEV is rebuilt from the modular code. UAT and production are not deployed.
**Scope:** Terraform for Azure resources, Entra objects and APIM configuration, applied from a laptop into a non-production subscription. Service code, Helm, Argo CD, Jenkins and VDI client configuration are out of scope.

## 1. Goal

One governed entry point for every AI workload in the organisation. Application teams register their app in Entra ID and get authentication, quota, audit and policy from the platform instead of building them.

| Path | Traffic | Governed by |
|---|---|---|
| LLM | Apps and agents calling models | APIM policies, then Azure OpenAI |
| MCP | VDI developer tools and apps calling tools | APIM, then the `mcp-gateway` service on AKS |

Only **DEV** is deployed. The same code deploys UAT and production from their own value files.

## 2. Decisions

| # | Decision |
|---|---|
| D1 | LLM access goes through APIM AI gateway policies to Azure OpenAI. No custom LLM gateway. |
| D2 | Onboarding is a Git manifest per application; applying it grants access in Entra. |
| D3 | AKS, private API server, Entra-only access, Azure CNI Overlay with Cilium, workload identity. |
| D4 | **Changed in 5.0.** Each environment has its own APIM instance, in its own resource group and VNet. |
| D5 | Two trust zones: **nonprod** (DEV, later UAT) and **prod**. Zone resources are never shared with the other zone. |
| D6 | DEV is East US only. Production regions are decided when production is built. |
| D7 | Every MCP exchange is captured in full; the request is recorded before any check. |
| D8 | The MCP pipeline is one service, `mcp-gateway`: capture and kill switch, server access, policy, server credentials. |
| D9 | **Deferred.** Front Door with WAF for the Claude connector is not built in DEV. |
| D10 | DEV reaches Key Vault, Event Hubs, storage and Azure OpenAI through **service endpoints** (free). Production uses private endpoints; that code is not written yet. |
| D11 | Event Hubs tier is a variable: Standard in DEV, Premium in production. Capture is off in DEV (about USD 73 a month). |
| D12 | On a Varonis timeout, read tools fail open and write tools fail closed; unclassified tools count as write. |
| D13 | Kill switch: two APIM named values per environment (global flag; list of client IDs and server names). |
| D14 | One path per MCP server: `/ai/mcp/<server>`. The LLM path is `/ai/llm`. |
| D15 | User tokens carry permissions in `scp` (`llm.invoke`, `mcp.invoke`), app tokens in `roles` (`LLM.Invoke.All`, `MCP.Invoke.All`). |
| D16 | Two resource groups: one per environment, one per zone for what the zone's environments share (state, log workspace, registry, alert mailbox, budget). |
| D17 | Stacks find each other's resources by name through the `naming` module. No stack reads another stack's state. |
| D18 | A resource is never reachable before its access rules exist: firewalls default to deny and admit only listed subnets and operator IPs. |
| D19 | **New.** Names follow Microsoft's Cloud Adoption Framework: `<type>-<workload>[-<role>]-<env or zone>-<region>`, no instance number. |
| D20 | **New.** Code is organised as reusable modules, deployable stacks (zone-scoped and environment-scoped) and per-environment values. One state per target and stack. |
| D21 | **New.** Operator access (state, registry push, cluster admin, Key Vault and model access in DEV) goes to a list of operators in the zone's values, not to whoever runs Terraform. |

## 3. Layout (D20)

```text
infra/
  modules/                 reusable building blocks, each with tests
  stacks/zone/             bootstrap, shared
  stacks/env/              foundation, data, apim, aks, identity, gateway, onboarding
  environments/nonprod/    zone values
  environments/dev/        environment values and onboarding manifests
  tf                       ./tf <target> <stack> <command>
```

How to deploy, add an environment or add a module: [infra/README.md](../infra/README.md).

## 4. Stacks, in apply order

| # | Stack | Scope | Holds |
|---|---|---|---|
| 1 | `bootstrap` | zone | Shared resource group, state storage account, operator access to state |
| 2 | `shared` | zone | Log Analytics, container registry, action group, subscription budget |
| 3 | `foundation` | env | Resource group, VNet, subnets (AKS system, AKS user, private endpoints, APIM), NSGs, service endpoints, Application Insights |
| 4 | `data` | env | Key Vault, Event Hubs, evidence storage with immutability, Azure OpenAI |
| 5 | `apim` | env | API Management instance |
| 6 | `aks` | env | Private AKS cluster, `mcp-gateway` workload identity and its rights |
| 7 | `identity` | env | Entra platform API (scopes, app roles), developer-tools client |
| 8 | `gateway` | env | Kill switch, APIM's rights, LLM API, MCP APIs |
| 9 | `onboarding` | env | Application manifests and their grants |

Each stack owns the diagnostic settings and alerts of its own resources.

## 5. Names in DEV (D19)

| Resource | Name |
|---|---|
| Resource groups | `rg-aiplat-dev-eus`, `rg-aiplat-shared-nonprod-eus`, `rg-aiplat-aksnodes-dev-eus` |
| Network | `vnet-aiplat-dev-eus`; `snet-aks-system`, `snet-aks-user`, `snet-private-endpoints`, `snet-apim`; `nsg-aiplat-<subnet>-dev-eus` |
| Storage | `staiplattfnonprodeus` (state), `staiplatevdeveus` (evidence) |
| Registry, workspace | `craiplatnonprodeus`, `log-aiplat-nonprod-eus`, `appi-aiplat-dev-eus` |
| Data | `kv-aiplat-dev-eus`, `evhns-aiplat-dev-eus` (`evh-mcp-exchanges`, `evh-llm-requests`), `oai-aiplat-dev-eus` |
| Gateway and compute | `apim-aiplat-dev-eus`, `pip-aiplat-apim-dev-eus`, `aks-aiplat-dev-eus` |
| Identities | `id-aiplat-aks-dev-eus`, `id-aiplat-akskubelet-dev-eus`, `id-aiplat-mcpgateway-dev-eus` |
| Alerting | `ag-aiplat-nonprod-eus`, `budget-aiplat-nonprod`, `alert-aiplat-<what>-dev-eus` |
| Entra | `aiplat-platform-api-dev` (`api://aiplat-platform-api-dev`), `aiplat-vdi-client-dev`, `aiplat-sample-app-dev` |

## 6. Security defaults

- No shared keys or local accounts where Azure allows turning them off; Entra authentication only.
- Service firewalls deny by default and admit only the subnets that call them and, in DEV, the operators' IPs.
- Managed identities and workload identity; no secrets in Terraform variables or state.
- Required tags on every resource group: `owner`, `env`, `data-class`, `cost-centre`.
- Audit logs of every resource go to the zone's Log Analytics workspace.
- Module defaults are production-grade; DEV's value files set the cheaper settings.

## 7. DEV sizing (cheapest option that works)

| Resource | DEV | About, per month |
|---|---|---|
| APIM | Developer, External mode, in the VNet | USD 54 with its public IP |
| AKS | Free tier, one `Standard_D2als_v6` node | USD 77 while running; stop it when idle |
| Event Hubs | Standard, 1 throughput unit, Capture off | USD 22 |
| Registry | Standard | USD 20 |
| Azure OpenAI | `gpt-5-mini`, GlobalStandard, 1,000 tokens per minute | pay per token |
| Key Vault, storage, Log Analytics (100 MB daily cap) | Standard, LRS | cents |

## 8. Open

- **Private endpoints for production (D10):** module and wiring to be written when production is built.
- **`mcp-gateway`:** service code outside this repo; DEV runs an echo stand-in. The Varonis timeout test (G9) needs the real service.
- **Front Door and the Claude connector sign-in (D9, G7):** deferred.
- **Capture into immutable storage (G4):** code is in place and off in DEV; turn `capture_enabled` on to test it.
