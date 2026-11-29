# ai-platform-steps

The AI platform's Terraform, rebuilt one module at a time so each piece can be read, run and tested on its own. Everything runs locally: pure-logic modules need no provider, and Azure modules are tested with `mock_provider`, so no Azure login and no cost.

The finished, production layout lives in [../ai-platform-infra](../ai-platform-infra). This folder is for learning; the design is in [../plans/ai_platform_plan.md](../plans/ai_platform_plan.md).

## How each step works

1. Read the step's module README: what it creates, why, and what to look at.
2. Run its example (`examples/NN-*`) to see real values with `terraform plan`.
3. Run its tests (`terraform test` in the module folder).
4. Try the "break it" exercise in the README and watch a test or validation fail.

Tools: Terraform `>= 1.9` (1.17.2 tested).

## Steps

| # | Module | What you learn | Azure provider |
|---|---|---|---|
| 1 | [naming](modules/naming) | Locals, variables, validation, outputs, preconditions, `terraform test` | none |
| 2 | network_spoke | VNet, subnets, NSG, route table; first `mock_provider` | azurerm |
| 3 | key_vault | RBAC-only vault, private endpoint, purge protection | azurerm |
| 4 | audit | Event Hubs, immutable evidence storage, Capture | azurerm |
| 5 | model_backend | Azure OpenAI account and deployments, no keys | azurerm |
| 6 | workload_identity | Managed identity plus federated credential | azurerm |
| 7 | aks_cluster | Private AKS: Entra-only access, overlay networking, node pools | azurerm |
| 8 | platform_api | Entra app: scopes, app roles, deterministic IDs | azuread |
| 9 | apim_ai_gateway | APIs and policies in an existing APIM | azurerm |
| 10 | public_edge | Front Door, WAF, Private Link origin | azurerm |
| 11 | app_onboarding | YAML manifests to Entra grants | azuread |
| 12 | stacks and roots | Composing modules, backends, apply order | all |
| 13 | bootstrap | State storage, pipeline identities, delegation limits | all |

Bootstrap is applied first in real life but taught last: it is easier once you know what it prepares for.
