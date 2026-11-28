# ai-platform-infra

Terraform for the AI Platform. The design is in [../plans/ai_platform_plan.md](../plans/ai_platform_plan.md); section numbers below refer to it.

## Status

| Item | State |
|---|---|
| M0 inventory script | Done, untested against a tenant |
| M0 gate tracker | Done, all gates open |
| M0 sign-in spike, cost estimate | Not started |
| `bootstrap` root and `ops_region` module | Done, tested with mocked providers, never applied |
| Other roots | Not started; blocked by gates |

## Layout

```text
modules/ops_region/        operations VNet, state private endpoint, plan and apply agent pools
environments/bootstrap/    state storage, pipeline identities, resource groups, agent regions
scripts/m0/inventory.sh    read-only Azure inventory for M0
docs/m0-gates.md           gate tracker
```

## Versions

Terraform 1.17.2 on agents (pinned in `inputs/*.tfvars`), `>= 1.9` required. azurerm `~> 5.15`, azuread `~> 3.10`, locked in each root's `.terraform.lock.hcl` for linux_amd64, darwin_arm64 and darwin_amd64.

azurerm 5.x no longer registers resource providers. The cloud team registers them; `scripts/m0/inventory.sh` reports their state.

## Tests

Run in each module and root directory:

```bash
terraform init -backend=false
terraform test
```

Tests use mocked providers and need no Azure access.
