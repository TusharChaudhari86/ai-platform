# ai_platform

## Purpose

Learning and experimentation only, in a personal Azure subscription. Not a production system.

## Layout and conventions

- `infra/modules/`: reusable modules. No provider or backend blocks; names and IDs come in as inputs; every module has mocked `terraform test` tests and a README.
- `infra/stacks/zone/*` and `infra/stacks/env/*`: deployable stacks. Module calls, name lookups and role-assignment glue only. Shared files (`backend.tf`, common variables, providers, versions) are links into `infra/stacks/_common`; edit them there.
- `infra/environments/<zone or env>/`: values only.
- **Run Terraform only through `infra/tf <target> <stack> <command>`**, never `terraform` directly in a stack folder. `plan` saves a plan; `apply` applies only that plan.
- Names come only from `infra/modules/naming` (Microsoft CAF: `<type>-<workload>[-<role>]-<env or zone>-<region>`, no instance number). Do not hard-code a resource name anywhere else.
- Stacks find each other's resources by name; never read another stack's state.
- Before committing: `infra/scripts/check.sh all` (or the pre-commit hook) must pass: fmt, validate, tflint, tests, Python script tests.
- Put a shell comment on its own line in READMEs, never after a command.

## Cost rule

- **Always choose the cheapest option** for every Azure resource: tier, SKU, node size, node count, retention, replication, add-ons.
- If the cheapest option cannot do what is needed (for example it cannot reach a private backend), use the next cheapest that can, and say why in the stack README.
- Before adding anything that bills while idle (APIM, AKS nodes, Event Hubs, Premium SKUs), state the approximate monthly cost.
- Keep production-grade settings as module defaults, so the same code can be reused with stronger values later; DEV tfvars set the cheap values.

## tfvars values rule

- **Never put dummy or placeholder values in `.tfvars`** (`example.com` emails, `changeme`, `xxx`, `<your-value>`, "replace with ..." comments). Resources get created with whatever is there.
- If a real value is needed and not known (email, domain, object ID, IP range, tenant-specific name), **ask the user for it before writing the tfvars**.
- Secrets still never go in tfvars; use Key Vault or environment variables.
