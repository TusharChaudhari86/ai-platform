# Step 1: naming

Every resource name in the platform comes from this module. It creates nothing; it only computes strings.

## Why it exists

- **One pattern everywhere.** `rg-aiplat-nonprod-landing-eus` tells you prefix, zone, purpose and region at a glance.
- **Roots find each other by name.** The `core` root can look up the spoke network with a data source using the name from here, instead of reading the `landing` root's state. Fewer state dependencies, smaller blast radius.
- **Azure limits checked before apply.** Key Vault and storage names must be 24 characters or fewer and globally unique. The precondition fails at plan time, not halfway through an apply.

## Two scopes (plan D5)

| Scope | Example | Why |
|---|---|---|
| Zone (`nonprod`, `prod`) | network, ARO cluster, Front Door | DEV and UAT share one cluster and one network in nonprod |
| Environment (`dev`, `uat`, `prod`) | Key Vault, Event Hubs, audit storage | Data and secrets never shared between environments |

## Terraform features in this step

| Feature | Where |
|---|---|
| `variable` with `validation` | [variables.tf](variables.tf): bad input fails before anything else runs |
| `locals` | [main.tf](main.tf): computed once, reused |
| `output` with `precondition` | [outputs.tf](outputs.tf): checks a result, not an input |
| `terraform test`, `expect_failures` | [tests/naming.tftest.hcl](tests/naming.tftest.hcl): asserts success and expected failure |

## Run it

```bash
cd examples/01-naming
terraform init          # nothing to download: no providers
terraform plan          # prints every name under "Changes to Outputs"

cd ../../modules/naming
terraform init
terraform test          # 6 passed, 0 failed
```

Also try `terraform console` in `examples/01-naming` after a plan, then type `module.dev_eastus.env.key_vault`.

## Break it

1. In `examples/01-naming/main.tf` set `zone = "staging"` and run `terraform plan`. The validation message from `variables.tf` appears.
2. Set `unique_suffix = "acme01"` and add `prefix = "aiplatform"`. The plan fails on the 24-character precondition and names the cause.
3. Set `location = "northeurope"`. It fails with an "Invalid index" error: the region has no code in `region_codes`. Question for you: should that be a validation instead? (Answer in step 2.)

Put the example back before moving on.
