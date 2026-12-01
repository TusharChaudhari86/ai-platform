# Module: naming

Every resource name and constructed resource ID, in Microsoft CAF form: `<type>-<workload>[-<role>]-<env or zone>-<region>`.

## What it guarantees

- `zone` output: names of zone-scoped resources (shared group, state account, registry, workspace, action group, budget).
- `env` output: names of environment-scoped resources; `null` when no `environment` is given, so a zone stack cannot reach environment names by mistake.
- `ids` output: resource IDs built from the names, so stacks reference each other's resources without reading another state (plan D17).
- Rejects an environment that does not belong to the zone, unknown regions, and storage or Key Vault names over 24 characters.
- `unique_token` (empty by default) is appended to globally unique names only, for when a name is already taken.

Used by: every stack.

## Inputs and outputs

See `variables.tf` and `outputs.tf`; every variable has a description and, where a wrong value is possible, a validation.

## Test

```bash
# from infra/
scripts/check.sh test modules/naming
```

Tests use a mocked provider: no Azure sign-in, nothing is created.
