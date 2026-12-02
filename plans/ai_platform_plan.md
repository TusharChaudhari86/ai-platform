# AI Platform | Terraform Plan

**Revision:** 5.4 · governance gateway on AKS for MCP and LLM (D26); 5.3 per-app grants, no app tokens for SSO frontends (D25); 5.2 access groups (D24); 5.1 MCP token exchange (D22, D23); 5.0 introduced modules, stacks and environments; 4.0 (the staged build) is kept at tag `stages-final`
**Status:** DEV is rebuilt from the modular code. UAT and production are not deployed.
**Scope:** Terraform for Azure resources, Entra objects and APIM configuration, applied from a laptop into a non-production subscription. Service code (the governance gateway lives in the separate repository `mcp-gateway`, D26), Helm, Argo CD, Jenkins and VDI client configuration are out of scope.

## 1. Goal

One governed entry point for every AI workload in the organisation. Application teams register their app in Entra ID and get authentication, quota, audit and policy from the platform instead of building them.

| Path | Traffic | Governed by |
|---|---|---|
| LLM | Apps and agents calling models | APIM, then the `mcp-gateway` service on AKS, then Azure OpenAI (D26) |
| MCP | VDI developer tools and apps calling tools | APIM, then the `mcp-gateway` service on AKS |

Only **DEV** is deployed. The same code deploys UAT and production from their own value files.

## 2. Decisions

| # | Decision |
|---|---|
| D1 | LLM access goes through APIM AI gateway policies. *5.4: then through the governance gateway (D26), not straight to Azure OpenAI; without `mcp_gateway_url` an environment keeps the direct path.* |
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
| D15 | User tokens carry permissions in `scp` (`llm.invoke`, `mcp.invoke`), app tokens in `roles` (one role per model and MCP server since 5.3, D25). |
| D16 | Two resource groups: one per environment, one per zone for what the zone's environments share (state, log workspace, registry, alert mailbox, budget). |
| D17 | Stacks find each other's resources by name through the `naming` module. No stack reads another stack's state. |
| D18 | A resource is never reachable before its access rules exist: firewalls default to deny and admit only listed subnets and operator IPs. |
| D19 | Names follow Microsoft's Cloud Adoption Framework: `<type>-<workload>[-<role>]-<env or zone>-<region>`, no instance number. |
| D20 | Code is organised as reusable modules, deployable stacks (zone-scoped and environment-scoped) and per-environment values. One state per target and stack. |
| D21 | Operator access (state, registry push, cluster admin, Key Vault and model access in DEV) goes to a list of operators in the zone's values, not to whoever runs Terraform. |
| D22 | **New in 5.1.** Two tokens on the MCP path. The caller's **front token** (audience: platform API) ends at APIM. APIM exchanges it at Entra for a **server token** (audience: the mcp-gateway API) and sends only that, with `x-client-app` and `x-correlation-id`. Users: on-behalf-of (`scp mcp.forward`, plus the user's access groups in `groups`, D24). Apps: on-behalf-of is not possible for app tokens, so APIM gets the token as the platform API (`roles MCP.Forward.All`) and names the app in `x-client-app`. If Entra refuses, APIM answers 403 and forwards nothing. Entra issues delegated tokens to users not assigned to an API ("assignment required" does not stop them; tested in DEV for both APIs), so user access is decided by access groups (D24), not by assignment. *5.2: the `MCP.Use` role of 5.1 is replaced by D24.* |
| D23 | **New in 5.1.** No secret for the exchange: APIM signs it with a user-assigned managed identity that the platform API trusts as a federated credential. mcp-gateway verifies every server token itself (signature, issuer, audience, `azp` = platform API, and `mcp.forward` with an access group that grants the server, or `MCP.Forward.All`) before any other step. |
| D24 | **New in 5.2.** Users get platform access through **access groups (RES)**: Entra security groups `RES-AIPLAT-<ENV>-<KEY>`, each granting a list of model deployments, MCP servers or SSO frontends (`environments/<env>/access.tfvars`). The groups are assigned to the platform and mcp-gateway APIs, whose tokens carry them in `groups` (`ApplicationGroup`: only assigned groups, so no overage from unrelated ones; works on the Entra Free tier, tested). APIM requires a group granting the requested model or server; mcp-gateway checks the server token's groups again; SSO frontends require assignment and are assigned the groups that grant them. A token with a group overage (`_claim_names`) is refused. Terraform owns the groups and their grants, never membership: the access request process (SailPoint; `stacks/env/identity/grant_access.py` in DEV) adds and removes members. Apps keep app roles (D15, D25). Removal takes effect when the user's token expires (about 1 hour). |
| D25 | **New in 5.3.** Apps are granted per model and per MCP server, and SSO frontends get no app roles. `platform_resources` in `access.tfvars` lists the models and MCP servers the platform offers; the platform API has one app role per entry, `LLM.Invoke.<model>` and `MCP.Invoke.<server>`. A manifest lists `llm_models` and `mcp_servers`; a background app (no `sso_redirect_uris`) gets exactly those roles, and APIM requires the role for the requested model or server. An SSO frontend gets only the delegated scopes: it can call only on behalf of a signed-in user, whose access groups decide (D24), so it cannot use its own credentials to sidestep them. Its client-credentials token request is refused by Entra (the platform API requires assignment). Access groups and manifests may grant only what `platform_resources` lists (checks in the identity, onboarding and gateway stacks). The 5.2 roles `LLM.Invoke.All` and `MCP.Invoke.All` are disabled (Entra deletes only disabled roles) and are removed in a later release. For apps, mcp-gateway still trusts the platform's `MCP.Forward.All` and `x-client-app`; the per-server check for apps is APIM's. |
| D26 | **New in 5.4.** The governance gateway `mcp-gateway` (repository `mcp-gateway`) runs on AKS behind an internal load balancer (`mcp_gateway_url`), and both paths go through it after APIM. APIM keeps its checks and exchanges the caller's token for a server token on the LLM path too (as D22); the gateway then runs four steps: (1) capture the full request to Event Hubs before any check, or to the `outbox` blob container, or refuse (D7), then its own kill switch (a ConfigMap: global, per server, model or app); (2) verify the server token itself and, for users, an access group that grants the server or model (the server token carries the user's groups at call time, so a revoke stops a user here even before their front token expires; groups that grant models are now assigned to the mcp-gateway API too); (3) policy: secrets and blocked phrases in prompts or tool arguments are refused, secrets and PII in answers redacted, tools classified read or write from the server's `readOnlyHint` with D12 on engine failure, denied tools hidden; (4) credentials: each MCP server's key from Key Vault, Azure OpenAI with the gateway's workload identity (`Cognitive Services OpenAI User`; the AKS subnets get the CognitiveServices service endpoint and the model account admits them). Every reply carries `x-gov-steps`. MCP servers without a `backend_url` in `gateway.tfvars` go through the gateway (`<mcp_gateway_url>/mcp/<server>`); DEV runs the internal server `platform-tools` there, and the echo stand-in stays as it was. |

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
| 3 | `foundation` | env | Resource group, VNet, subnets (AKS system and APIM; AKS user and private endpoints where needed, not in DEV), NSGs, service endpoints, Application Insights |
| 4 | `data` | env | Key Vault, Event Hubs, evidence storage with immutability, Azure OpenAI |
| 5 | `apim` | env | API Management instance and its token-exchange identity |
| 6 | `aks` | env | Private AKS cluster, `mcp-gateway` workload identity and its rights |
| 7 | `identity` | env | Entra platform API (scopes, app roles), developer-tools client, mcp-gateway API (server-token audience) |
| 8 | `gateway` | env | Kill switch, APIM's rights, federated credential for the token exchange, LLM API, MCP APIs |
| 9 | `onboarding` | env | Application manifests and their grants |

Each stack owns the diagnostic settings and alerts of its own resources.

## 5. Names in DEV (D19)

| Resource | Name |
|---|---|
| Resource groups | `rg-aiplat-dev-eus`, `rg-aiplat-shared-nonprod-eus`, `rg-aiplat-aksnodes-dev-eus` |
| Network | `vnet-aiplat-dev-eus`; `snet-aks-system`, `snet-apim` (`snet-aks-user`, `snet-private-endpoints` outside DEV); `nsg-aiplat-<subnet>-dev-eus` |
| Storage | `staiplattfnonprodeus` (state), `staiplatevdeveus` (evidence) |
| Registry, workspace | `craiplatnonprodeus`, `log-aiplat-nonprod-eus`, `appi-aiplat-dev-eus` |
| Data | `kv-aiplat-dev-eus`, `evhns-aiplat-dev-eus` (`evh-mcp-exchanges`, `evh-llm-requests`), `oai-aiplat-dev-eus` |
| Gateway and compute | `apim-aiplat-dev-eus`, `pip-aiplat-apim-dev-eus`, `aks-aiplat-dev-eus` |
| Identities | `id-aiplat-aks-dev-eus`, `id-aiplat-akskubelet-dev-eus`, `id-aiplat-mcpgateway-dev-eus`, `id-aiplat-apim-dev-eus` |
| Alerting | `ag-aiplat-nonprod-eus`, `budget-aiplat-nonprod`, `alert-aiplat-<what>-dev-eus` |
| Entra | `aiplat-platform-api-dev` (`api://aiplat-platform-api-dev`), `aiplat-vdi-client-dev`, `aiplat-mcp-gateway-dev` (`api://aiplat-mcp-gateway-dev`), `aiplat-sample-app-dev` |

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
- **`mcp-gateway`:** built (D26, repository `mcp-gateway`) with built-in policy rules. Varonis is not wired in; the D12 rule for an engine that fails is in place, so the timeout test (G9) needs only the engine. One replica in DEV; the echo stand-in can be removed once nothing uses it.
- **TLS between APIM and mcp-gateway:** the hop is HTTP inside the VNet and now carries a server token. The token is valid only for mcp-gateway and only APIM's subnet reaches it, but the real service should terminate TLS with a certificate from Key Vault.
- **Per-server access in Entra:** one server-token audience for all MCP servers; which server and tool a caller may use is mcp-gateway's check. For apps, mcp-gateway sees only the platform's `MCP.Forward.All` and the app in `x-client-app`; mcp-gateway trusts APIM's per-server check for apps (D25).
- **Remove the retired roles `LLM.Invoke.All` and `MCP.Invoke.All`** once no environment assigns them (D25).
- **WAF and IP checks before APIM (diagram step 2):** needs Front Door Premium (D9), deferred.
- **Front Door and the Claude connector sign-in (D9, G7):** deferred.
- **Capture into immutable storage (G4):** code is in place and off in DEV; turn `capture_enabled` on to test it.
