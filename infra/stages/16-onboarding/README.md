# Stage 16: onboarding

Onboards applications from manifests in Git (plan D2). Each YAML file in `../../onboarding/<env>/` describes one app; this stage grants what it asks for as app roles on the platform API (stage 11).

| Manifest field | Effect |
|---|---|
| `llm: true` | App role `LLM.Invoke.All`: may call `/ai/llm` (stage 13) |
| `mcp_servers: [...]` (non-empty) | App role `MCP.Invoke.All`: may call `/ai/mcp/<server>` (stage 14); `mcp-gateway` enforces which servers |
| `client_id` | The app's own Entra registration, looked up |
| `create_registration: true` | **Test fixtures only:** the platform registers the app itself |

Deleting a manifest removes its grants on the next apply. A `check` block rejects a manifest without a lowercase name, an owner email, or exactly one of `client_id` and `create_registration`.

## DEV

[`onboarding/dev/sample-app.yaml`](../../onboarding/dev/sample-app.yaml) onboards `aiplat-dev-sample-app`, a test fixture with `llm: true` and `mcp_servers: [echo]`.

No client secret is created by Terraform, so none is in state. `test-app.sh` creates one when you test:

1. a new secret that **expires after 1 day**, piped straight into Key Vault as `sample-app-client-secret` (never printed);
2. an app token for the platform API (client credentials), which carries `roles: LLM.Invoke.All MCP.Invoke.All`;
3. a call to the LLM API and to the MCP echo API through APIM.

```bash
./test-app.sh
```

Expected:

```text
   roles: LLM.Invoke.All MCP.Invoke.All
   LLM: HTTP 200, answer: app ok
   MCP echo: HTTP 200, caller seen by mcp-gateway: <the app's client ID>
```

The MCP call needs AKS running and the stand-in deployed (stage 14).

To block the app without removing it, add its client ID to the `kill-switch-blocklist` named value (stage 13).

## Test without Azure

```bash
terraform init -backend=false
# 3 passed, mocked provider, manifests in tests/manifests/
terraform test
```

## Plan and apply

```bash
terraform init -reconfigure -backend-config=../../env/dev/backend.hcl -backend-config="key=dev/16-onboarding.tfstate"
# must be dev/16-onboarding.tfstate
jq -r .backend.config.key .terraform/terraform.tfstate
terraform plan -var-file=../../env/dev/common.tfvars -var-file=../../env/dev/16-onboarding.tfvars -out=tfplan
terraform apply tfplan
terraform output apps
```

Expect 4 to create for the sample app: registration, service principal, two role assignments.

## If something goes wrong

| Symptom | Cause |
|---|---|
| `check.manifests_are_valid` warning | A manifest is incomplete; nothing is granted until it is fixed |
| `test-app.sh`: no token with roles | Role assignments take up to a few minutes to reach tokens; run it again |
| 403 `does not grant llm.invoke or LLM.Invoke.All` | The manifest has `llm: false`, or the token predates the grant |
| `AADSTS7000215` invalid client secret | The 1-day secret expired; run `test-app.sh` again |

## Reused for production

Production runs this folder with `manifest_dir = "../../onboarding/prod"`; manifests there use `client_id`, never `create_registration`.
