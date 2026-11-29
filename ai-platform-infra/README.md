# ai-platform-infra

Terraform and pipeline code for the AI Platform. The design is in [../plans/ai_platform_plan.md](../plans/ai_platform_plan.md); section numbers below refer to it.

Nothing here has been applied to Azure. Every module, stack and root is tested with mocked providers only; the gates in plan §12 decide the parts that need a real tenant.

## Layout

```text
modules/        reusable building blocks, one concern each
stacks/         compositions of modules, one per kind of root
environments/   thin roots: providers, backend and inputs per zone or environment
scripts/        pipeline checks, onboarding validator, M0 tools, root generator
spike/          M0 sign-in spike (gate G7), throwaway
local/          request path simulated on a laptop: no Azure, no Docker
docs/           gate tracker and cost estimate
Jenkinsfile     Terraform pipeline (plan §8)
```

| Modules | Purpose |
|---|---|
| [naming](modules/naming) | Every resource name; roots find each other by name |
| [ops_region](modules/ops_region) | Terraform agent pools and state private endpoint (bootstrap) |
| [network_spoke](modules/network_spoke) | Spoke VNet, AKS node subnets, private endpoint subnet, firewall route |
| [aks_cluster](modules/aks_cluster) | Private AKS: Entra-only access, overlay networking, workload identity |
| [key_vault](modules/key_vault), [audit](modules/audit), [model_backend](modules/model_backend) | Environment services |
| [workload_identity](modules/workload_identity) | Secretless identity per workload |
| [platform_api](modules/platform_api), [app_onboarding](modules/app_onboarding) | Entra platform API and per-app grants |
| [apim_ai_gateway](modules/apim_ai_gateway), [public_edge](modules/public_edge) | APIM configuration and Front Door entrance |

| Stack | Root(s) | Scope |
|---|---|---|
| [landing](stacks/landing) | `nonprod/landing`, `prod/landing` | Zone, per region |
| [core](stacks/core) | `dev/core`, `uat/core`, `prod/core` | Environment, per region |
| [cluster](stacks/cluster) | `nonprod/cluster`, `prod/cluster` | Zone, per region |
| [gateway](stacks/gateway) | `dev/gateway`, `uat/gateway`, `prod/gateway` | Environment |
| [edge](stacks/edge) | `nonprod/edge`, `prod/edge` | Zone |
| [onboarding](stacks/onboarding) | `dev/onboarding`, `uat/onboarding`, `prod/onboarding` | Environment |

[environments/bootstrap](environments/bootstrap) is a full root applied by a person, never by the pipeline.

Apply order: `bootstrap` → `landing` → `core` → `cluster` → `gateway` → `edge` → `onboarding`. In production, regional roots run for `eastus` and then `westus`.

## Working on it

Roots under `environments/<zone|env>/<stack>` are generated from their stack. After changing a stack's variables or outputs:

```bash
python scripts/dev/generate_roots.py
terraform fmt -recursive .
```

All checks that need no Azure access, in one go (Terraform tests and validate, script tests, spike tests, the local harness and its smoke run):

```bash
scripts/dev/test_local.sh                   # add --skip-terraform for the Python checks only
```

The pipeline's merge request stage runs only the first part:

```bash
python3 -m venv scripts/.venv && scripts/.venv/bin/pip install -r scripts/requirements-dev.txt
PYTHON=scripts/.venv/bin/python scripts/ci/static_checks.sh
```

To exercise the runtime rules (token checks, kill switch, Varonis timeouts, capture and outbox) without Azure, see [local/](local).

## Versions

Terraform 1.17.2 on agents, `>= 1.9` required. azurerm `~> 5.15`, azuread `~> 3.10`, locked per root for linux_amd64, darwin_arm64 and darwin_amd64. azurerm 5.x registers no resource providers; the cloud team does, and `scripts/m0/inventory.sh` reports their state.

## Status

| Item | State |
|---|---|
| M0 inventory script, gate tracker | Done; inventory not yet run against the tenant |
| M0 sign-in spike | Built and unit-tested; not run against Entra |
| M0 cost estimate | First estimate in [docs/cost-estimate.md](docs/cost-estimate.md) |
| Modules, stacks, roots, pipeline | Done; tested with mocked providers; never applied |
| Local harness | 77 scenario tests and 17 smoke scenarios pass; findings in [local/README.md](local/README.md#findings-so-far) |
| Gates G1–G9 | Open; see [docs/m0-gates.md](docs/m0-gates.md) |
