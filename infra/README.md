# infra

Terraform for the AI platform. The design is in [../plans/ai_platform_plan.md](../plans/ai_platform_plan.md).

**Terraform procures Azure resources only**: resource groups, network, Log
Analytics, registry, APIM instance, Key Vault, Event Hubs, storage, Azure
OpenAI, AKS, managed and workload identities, role assignments, monitoring.
All configuration on top of them is owned elsewhere:

- **APIM APIs, policies, loggers, kill-switch named values and every Entra
  object** (platform API, mcp-gateway API, VDI client, access groups, app
  roles, onboarded apps): the local admin UI's reconciler,
  [`../admin-ui`](../admin-ui), from `admin-ui/config/<env>/`.
- **Secrets**: added by hand to Key Vault; nothing creates them.
- **mcp-gateway runtime settings**: the Helm chart in the `mcp-gateway` repository.

```text
modules/                 reusable building blocks; no provider or backend configuration
stacks/
  zone/                  deployed once per zone (nonprod, prod)
    bootstrap/  shared/
  env/                   deployed once per environment (dev, uat, prod)
    foundation/  data/  apim/  aks/  gateway/
    identity/            retired stack: only grant_access.py remains
  _common/               files linked into every stack: variables, providers, backend
environments/
  nonprod/               zone values: backend.hcl, zone.tfvars, <stack>.tfvars
  dev/                   environment values: env.tfvars, <stack>.tfvars, network.tfvars
tf                       wrapper: ./tf <target> <stack> <command>
scripts/                 check.sh, update-my-ip.sh, pre-commit-check.sh
```

## How it fits together

- **Modules** hold the resources and their security defaults. They take names and IDs as inputs and are tested on their own.
- **Stacks** are the deployable units: module calls, name lookups and role-assignment glue. The same stack code serves every environment.
- **Environments** are values only. Adding an environment adds a folder of `.tfvars`, no code.
- **Zone and environment are separate scopes.** A zone (`nonprod`, `prod`) holds what its environments share: state, log workspace, registry, alert mailbox, budget. Everything else belongs to one environment, including its own APIM.
- **One state per target and stack**: `nonprod/shared.tfstate`, `dev/aks.tfstate`, and so on, in the zone's state account.
- **Stacks find each other's resources by name**, through `modules/naming` (Microsoft CAF: `<type>-<workload>[-<role>]-<env or zone>-<region>`). No stack reads another stack's state.
- **Each stack owns the diagnostics and alerts of its own resources.**

## Stacks, in apply order

| # | Stack | Scope | Holds |
|---|---|---|---|
| 1 | [bootstrap](stacks/zone/bootstrap) | zone | Shared resource group, state storage account |
| 2 | [shared](stacks/zone/shared) | zone | Log Analytics, container registry, action group, budget |
| 3 | [foundation](stacks/env/foundation) | env | Resource group, VNet, subnets, NSGs, Application Insights |
| 4 | [data](stacks/env/data) | env | Key Vault, Event Hubs, evidence storage, Azure OpenAI |
| 5 | [apim](stacks/env/apim) | env | API Management instance (about 45 minutes) |
| 6 | [aks](stacks/env/aks) | env | AKS cluster, mcp-gateway workload identity |
| 7 | [gateway](stacks/env/gateway) | env | APIM's rights on the model and audit hubs; the mcp-gateway address |

Then, outside Terraform: Plan and Apply in the [admin UI](../admin-ui) (Entra and APIM configuration), add the secrets to Key Vault, and deploy mcp-gateway.

`apim` needs only `foundation`, so it can create while `data` and `aks` are applied.

## The wrapper

Always use `./tf`, never `terraform` directly in a stack folder (a stack has no backend settings of its own, on purpose).

```bash
./tf <target> <stack> <command>

./tf nonprod shared plan         # zone stack: target is a zone
./tf dev aks plan                # environment stack: target is an environment
./tf dev aks apply               # applies the plan just saved, and only that
./tf dev gateway output
./tf dev aks destroy             # asks you to type dev/aks
```

What it guarantees:
- The state key is always `<target>/<stack>.tfstate`, with a separate working directory per target and stack, so one stack can never read or write another's state.
- A zone stack refuses an environment target, and the reverse.
- Var files are layered: `environments/<zone>/zone.tfvars`, then `environments/<env>/env.tfvars`, then `environments/<target>/<stack>.tfvars`. A stack that links `_common/<x>_variables.tf` as `common_<x>.tf` also gets `environments/<env>/<x>.tfvars`: `network.tfvars` (which subnets exist) for foundation, aks and data.

## Deploy an environment from nothing

```bash
az login --tenant <tenant>
az account set --subscription <subscription>

# zone, once
./tf nonprod bootstrap --local plan && ./tf nonprod bootstrap --local apply
./tf nonprod bootstrap migrate-state
./tf nonprod shared plan && ./tf nonprod shared apply

# environment
for stack in foundation data apim aks gateway; do
  ./tf dev $stack plan && ./tf dev $stack apply || break
done

# Entra and APIM configuration: Plan, then Apply, in the local admin UI
make -C ../admin-ui run ENV=dev

# secrets by hand (see mcp-gateway docs/secrets.md), then the gateway (in ../mcp-gateway)
IMAGE_REGISTRY=ghcr.io/<owner> deploy/deploy.sh dev
```

Read each plan before applying it. Resource providers are registered once per subscription with `az provider register`; each stack's README lists the ones it needs.

## Add an environment

1. Create `environments/<env>/env.tfvars` with `environment = "<env>"`, and add `<env>` to `environments` in its zone's `zone.tfvars`.
2. Copy `environments/dev/*.tfvars` and set that environment's values (address range, sizes, tiers). The code defaults are production-grade; DEV's files set the cheap values.
3. Add `admin-ui/config/<env>/platform.yaml` and `access.yaml` (start from `admin-ui/config.example/`).
4. Run the environment stacks in order with `./tf <env> <stack> ...`.

A new zone (production) additionally needs `environments/<zone>/zone.tfvars`, `backend.hcl` and `shared.tfvars`, and the two zone stacks first. Production also needs private endpoints, which are not built yet: DEV uses service endpoints.

## Add a module or a stack

- **Module:** `modules/<name>/` with `versions.tf` (minimum provider versions, no provider block), `variables.tf` (descriptions and validations), `main.tf`, `outputs.tf`, `tests/<name>.tftest.hcl` (mocked provider) and a README. Take names and IDs as inputs; do not call `naming` from a module.
- **Stack:** `stacks/<scope>/<name>/` with links to `stacks/_common` (backend, common variables, provider, versions), then `variables.tf`, `main.tf`, `outputs.tf`, tests and a README. Call `naming` once and pass names into modules.

## Checks

No Azure access needed:

```bash
# fmt, validate, tflint and tests for every module and stack, plus the Python scripts' tests
scripts/check.sh all
# one folder
scripts/check.sh test modules/key_vault
# only the Python scripts' tests (needs uv)
scripts/check.sh py
# once: run the checks before every commit
pre-commit install
pre-commit run --all-files
```

Tests use `terraform test` with mocked providers. Module tests cover behaviour and validations; stack tests cover names, wiring and a second environment.

## If your IP changes

Terraform returns `403 AuthorizationFailure`, because the state account admits only `operator_ips`. Run `scripts/update-my-ip.sh`, then apply the stacks it lists.

Tools: Terraform 1.11 or later (1.17.2 tested), Azure CLI, `jq`, tflint, pre-commit. Providers: azurerm `~> 5.15`, azuread `~> 3.10`.
