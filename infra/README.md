# infra

Terraform for the AI platform, built one stage at a time for DEV and reusable for UAT and production. The design is in [../plans/ai_platform_plan.md](../plans/ai_platform_plan.md) (revision 4.0).

```text
modules/naming/          every name, from environment and location
onboarding/<env>/        one YAML manifest per onboarded application (stage 16)
scripts/                 update-my-ip.sh
stages/NN-<name>/        one Terraform root and state per stage
env/dev/                 DEV values: common.tfvars, backend.hcl, per-stage tfvars
```

Every stage folder has a README with what it creates, its cost, test, plan, apply and check commands.

| Stage | Status |
|---|---|
| [01-foundation](stages/01-foundation): resource groups and state storage | Applied in DEV, state in Azure |
| [02-network](stages/02-network): VNet, subnets, NSGs | Applied in DEV |
| [03-observability](stages/03-observability): Log Analytics, App Insights | Applied in DEV |
| [04-registry](stages/04-registry): container registry | Applied in DEV |
| [05-key-vault](stages/05-key-vault): Key Vault | Applied in DEV |
| [06-audit](stages/06-audit): Event Hubs, evidence storage | Applied in DEV |
| [07-models](stages/07-models): Azure OpenAI | Applied in DEV |
| [08-apim](stages/08-apim): API Management | Applied in DEV |
| [09-aks](stages/09-aks): AKS cluster | Applied in DEV |
| [10-private-access](stages/10-private-access): private access | DEV uses service endpoints in stages 2, 5, 6, 7 instead; applied |
| [11-entra](stages/11-entra): platform API registration | Applied in DEV |
| [12-identities](stages/12-identities): identities, rights, immutability | Applied in DEV |
| [13-apim-llm](stages/13-apim-llm): APIM LLM API | Applied in DEV; end-to-end call works |
| [14-apim-mcp](stages/14-apim-mcp): APIM MCP API | Applied in DEV with an echo stand-in for mcp-gateway |
| [15-monitoring](stages/15-monitoring): diagnostics, alerts, budget | Applied in DEV |
| [16-onboarding](stages/16-onboarding): app manifests | Applied in DEV; sample app calls both paths |

Run `init` **inside** the stage folder, with that stage's own key. Running a later stage's `init` from the wrong folder points the folder at another stage's state, and the next apply there would delete that stage's resources. Check before planning:

```bash
# must be dev/<this folder>.tfstate
jq -r .backend.config.key .terraform/terraform.tfstate
```

Every stage after the first is applied the same way:

```bash
cd stages/NN-<name>
terraform init -backend-config=../../env/dev/backend.hcl -backend-config="key=dev/NN-<name>.tfstate"
terraform plan -var-file=../../env/dev/common.tfvars -out=tfplan
terraform apply tfplan
```

If Terraform returns `403 AuthorizationFailure`, your public IP changed: run `scripts/update-my-ip.sh`, then re-apply the stages it lists.

Tools: Terraform 1.9 or later (1.17.2 tested), Azure CLI, azurerm `~> 5.15`. Every stage has `terraform test` with a mocked provider, runnable without Azure.
