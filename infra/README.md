# infra

Terraform for the AI platform, built one stage at a time for DEV and reusable for UAT and production. The design is in [../plans/ai_platform_plan.md](../plans/ai_platform_plan.md) (revision 4.0).

```text
modules/naming/          every name, from environment and location
stages/NN-<name>/        one Terraform root and state per stage
env/dev/                 DEV values: common.tfvars, backend.hcl, per-stage tfvars
```

| Stage | Status |
|---|---|
| [01-foundation](stages/01-foundation): resource groups and state storage | Applied in DEV, state in Azure |
| [02-network](stages/02-network): VNet, subnets, NSGs | Applied in DEV |
| [03-observability](stages/03-observability): Log Analytics, App Insights | Ready to apply |
| 04-registry to 16-onboarding | Written after the previous stage is applied (plan §4) |

Every stage after the first is applied the same way:

```bash
cd stages/NN-<name>
terraform init -backend-config=../../env/dev/backend.hcl -backend-config="key=dev/NN-<name>.tfstate"
terraform plan -var-file=../../env/dev/common.tfvars -out=tfplan
terraform apply tfplan
```

Tools: Terraform 1.9 or later (1.17.2 tested), Azure CLI, azurerm `~> 5.15`. Every stage has `terraform test` with a mocked provider, runnable without Azure.
