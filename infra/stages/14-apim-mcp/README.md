# Stage 14: APIM MCP API

Publishes the MCP path: one APIM API per MCP server at `/ai/mcp/<server>` (plan D14), each sent to `mcp-gateway` on AKS, which captures every exchange, checks policy and calls the server (plans D7, D8).

`mcp-gateway` is service code outside this repo and does not exist yet. Until it does, DEV runs a **stand-in**: an echo server that answers every request with what it received, so the APIM, VNet and AKS path can be tested.

| Item | Name in DEV | Notes |
|---|---|---|
| Backend | `mcp-echo` | `http://10.20.0.250`, the stand-in's internal load balancer |
| API | `mcp-echo` | Path `ai/mcp/echo`, HTTPS only, no subscription key; `POST` and `GET` on any path |
| Policy | `policies/mcp.xml.tftpl` | See below |
| Stand-in (Kubernetes, not Terraform) | namespace `mcp-gateway` | `k8s/echo-stub.yaml`, deployed by `deploy-stub.sh` |

## What the policy does, in order

1. **Kill switch:** `kill-switch-global` `true`: 503 (named values from stage 13).
2. **Token:** valid Entra token for the platform API, else 401.
3. **Permission:** users need `mcp.invoke` in `scp`, apps `MCP.Invoke.All` in `roles`, else 403.
4. **Block list:** caller's client ID **or this server's name** in `kill-switch-blocklist`: 403. Add `echo` to the list to switch off just this server.
5. **Caller passed on:** `x-aiplat-caller-id`, `x-aiplat-user-id` and `x-aiplat-mcp-server` headers; the caller's token is removed before the request leaves APIM.

APIM writes no MCP audit records itself: `mcp-gateway` sends every exchange to `mcp-exchanges` (stage 12 gave its identity that right).

## The stand-in

- Image `echo-server:0.9.2`, copied into the registry (`az acr import`), so AKS pulls only from ACR.
- Runs as its own service account `echo-stub` with **no Azure identity and no Kubernetes token**, and with the echo server's file, environment and host features off. An echo server answers callers with what they ask for, so it must never hold the mcp-gateway identity; the `mcp-gateway` service account is left for the real service.
- Non-root, read-only filesystem, no Linux capabilities.
- Internal load balancer with fixed address `10.20.0.250` in `snet-aks-system`.
- Network policy: only the APIM subnet (`10.20.3.0/24`) may reach it; other pods in the cluster cannot.

**Cost:** AKS creates a second, internal load balancer for it, about USD 0.60 a day. Remove the stand-in when you are not testing:

```bash
./deploy-stub.sh delete
./deploy-stub.sh apply
```

AKS must be running for either.

## Test without Azure

```bash
terraform init -backend=false
# 3 passed, mocked providers
terraform test
```

## Deploy, plan and apply

```bash
# The stand-in first (APIM can be created without it, but calls fail until it runs)
./deploy-stub.sh apply

terraform init -reconfigure -backend-config=../../env/dev/backend.hcl -backend-config="key=dev/14-apim-mcp.tfstate"
# must be dev/14-apim-mcp.tfstate
jq -r .backend.config.key .terraform/terraform.tfstate
terraform plan -var-file=../../env/dev/common.tfvars -var-file=../../env/dev/14-apim-mcp.tfvars -out=tfplan
terraform apply tfplan
```

Expect 5 to create per server.

## Try it

```bash
URL=https://apim-aiplat-nonprod-eus-tdc.azure-api.net/ai/mcp/echo/mcp
TOKEN=$(az account get-access-token --scope api://aiplat-dev-platform-api/mcp.invoke --query accessToken -o tsv)

# 200: the stand-in echoes the request; note the x-aiplat-* headers and no Authorization header
curl -s -X POST "$URL" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/list"}' | jq '{path: .http.originalUrl, headers: .request.headers, body: .request.body}'

# 401 without a token
curl -s -o /dev/null -w '%{http_code}\n' -X POST "$URL" -d '{}'

# Another pod in the cluster cannot reach the stand-in (prints "blocked")
az aks command invoke -g rg-aiplat-dev-eus --name aks-aiplat-dev-eus \
  --command "kubectl run np-test --rm -i --restart=Never --image=mcr.microsoft.com/azurelinux/base/core:3.0 --command -- sh -c 'curl -s -m 5 http://10.20.0.250/ || echo blocked'"
```

## Adding a real MCP server

Add an entry to `mcp_servers` in `../../env/dev/14-apim-mcp.tfvars` with `mcp-gateway`'s address for that server, then plan and apply. Each entry becomes `/ai/mcp/<name>`.

## If something goes wrong

| Symptom | Cause |
|---|---|
| 500 or 504 from APIM | The stand-in is not running (`./deploy-stub.sh apply`), AKS is stopped, or the load balancer has no address yet |
| `<pending>` external IP | The address is taken or outside `snet-aks-system`; the AKS identity needs Network Contributor on the VNet (stage 9) |
| 403 `does not grant mcp.invoke` | Token asked for `llm.invoke` only; request the `mcp.invoke` scope |
| APIM rejects the policy on apply | Stage 13 (named values) not applied |

## Reused for production

Production runs this folder with `env/prod/14-apim-mcp.tfvars` listing the approved servers and `mcp-gateway`'s addresses. The stand-in is not deployed.
