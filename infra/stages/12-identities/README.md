# Stage 12: identities and rights

**Status:** planned. The code is written after stage 11 is applied and checked; names and settings below are the intended design and may change then.

Grants each component exactly the access it needs, and finishes the audit path.

| Identity | Gets | On |
|---|---|---|
| `id-aiplat-dev-eus-mcp-gateway` (user-assigned, federated to the AKS service account) | Key Vault Secrets User | Key Vault |
| same | Azure Event Hubs Data Sender | `mcp-exchanges` |
| same | Storage Blob Data Contributor | `outbox` container |
| same | Monitoring Metrics Publisher | App Insights |
| APIM managed identity | Cognitive Services OpenAI User | Azure OpenAI |
| APIM managed identity | Azure Event Hubs Data Sender | `llm-requests` |
| Event Hubs namespace identity | Storage Blob Data Contributor | `evidence` container |

Also:

- Event Hubs Capture from both hubs into `evidence`, written with the namespace's managed identity.
- Time-based immutability on `evidence`, unlocked in DEV so it can still be changed; locked in production. Tests open item G4.

## Depends on

Stages 3 to 9 and 11.

## Decide at this stage

| Input | Notes |
|---|---|
| Kubernetes namespace and service account for `mcp-gateway` | Must match the Helm chart |
| Evidence retention | Short in DEV |
