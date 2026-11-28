# gateway stack

Platform API and APIM configuration for one environment (plan §9.4), applied by `environments/<env>/gateway`.

- Entra platform API and platform-owned clients (`modules/platform_api`). On-behalf-of trust is created for the gateway identity in each region once `mcp.enabled` is true.
- APIM objects in the APIM owner's subscription through provider `azurerm.apim` (`modules/apim_ai_gateway`). The LLM backend is the primary region's model account; the audit logger targets the primary region's `llm-audit` hub.

## Two applies in DEV (plan §7)

1. **M2**, before the cluster: `mcp.enabled = false`. Only the LLM API exists.
2. **M3**, after `cluster`: `mcp.enabled = true` and `mcp.backend_url` set to the gateway's route on the cluster's private ingress.

The apply-gateway identity needs the APIM owner's custom role on the instance and Reader on the platform resource groups (bootstrap grants the latter).
