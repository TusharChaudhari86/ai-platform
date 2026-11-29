# Plan checks

`plan_checks.py` runs the plan rules from plan section 8 over a Terraform plan in JSON form. The pipeline runs it after the post-merge plan and before the approval hold. It needs only the Python 3.11 standard library.

| Rule | Fails when |
|---|---|
| `protected-delete` | A delete or replace touches an AKS cluster (AzureRM or AzAPI), Key Vault, Event Hubs namespace, storage account, container registry or Cognitive Services account. |
| `public-access` | A resource that is not being deleted has `public_network_access_enabled = true` or `public_network_access = "Enabled"`, the root kind is not `edge`, and the resource has no approved `public-access-exception` tag. Each approved value in `APPROVED_PUBLIC_ACCESS_EXCEPTIONS` is bound to one root kind, resource type and address suffix; today only `G4-event-hubs-capture` for the audit storage account in `core`. The same tag on any other resource still fails. |
| `required-tags` | A create or update of a resource with a `tags` attribute lacks `owner`, `env`, `data-class` or `cost-centre`. Tags unknown until apply are not a failure. |
| `apim-prefix` | An `azurerm_api_management_*` object has a `name` (or `api_name` when it has no `name`, and `display_name` on named values) that does not start with `aiplat-`. A name unknown until apply, or an object with neither attribute (instance-wide policy or diagnostic), also fails. |

Data sources are ignored.

## Usage

```bash
terraform show -json tfplan > tfplan.json
python3 scripts/ci/plan_checks.py tfplan.json --root-kind core --json-report plan-checks.json
```

`--root-kind` is one of `bootstrap`, `landing`, `core`, `cluster`, `gateway`, `edge`, `onboarding`.

For the `onboarding` root, run the rules first, then classify the plan:

```bash
python3 scripts/ci/plan_checks.py tfplan.json --root-kind onboarding --classify-onboarding
```

This prints `auto` when every change is a plain create or delete of `azuread_app_role_assignment` or `azuread_application_pre_authorized`, and `review` otherwise (including replaces and updates). `auto` lets the pipeline skip the second approval (plan section 6). Classification does not run the rules.

## Exit codes

| Code | Meaning |
|---|---|
| 0 | Pass (or classification printed) |
| 1 | One or more violations |
| 2 | Usage error, or the plan file is unreadable or not plan JSON |

## Tests

From the repository root, after creating `scripts/.venv` (see `scripts/requirements-dev.txt`):

```bash
scripts/.venv/bin/pytest scripts/ci/tests --cov=scripts/ci
```
