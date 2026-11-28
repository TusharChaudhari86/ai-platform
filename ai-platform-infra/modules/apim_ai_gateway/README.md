# apim_ai_gateway

Platform APIs inside an existing APIM instance (plan §9.4, D1, D13, D14, D15). Creates only `aiplat-<env>-*` objects and never touches the instance, global policy or other teams' APIs. The calling stack passes the APIM subscription's provider.

| Object | Purpose |
|---|---|
| `aiplat-<env>-auth` policy fragment | Validates the Entra token (tenant, both audiences), strips caller-supplied `X-Aiplat-*` headers, works out delegated or app-only, client and caller, and evaluates the kill switch |
| `aiplat-<env>-kill-switch`, `-kill-list` named values | `on`/`off`, and a comma list of client IDs and server names. Terraform ignores later value changes |
| MCP API `<prefix>/ai/mcp` | `POST`, `GET`, `DELETE` on `/{server}`; anonymous `/{server}/.well-known/oauth-protected-resource`. Requires `mcp.invoke` or `Mcp.Invoke`; per-user or per-app rate limit; stamps `X-Aiplat-Killed` for the gateway; unbuffered, no retries; 401 carries `resource_metadata` |
| LLM API `<prefix>/ai/llm` | Tier from `scp` (users) or `roles` (apps); `llm-token-limit` per client ID; token metrics; APIM managed identity to the model; metadata-only audit event to Event Hubs; killed calls refused and logged |

Set `mcp = null` for the M2 slice before the cluster exists.

## Not verified against a live APIM

- Policy expressions use only constructs from Microsoft's policy reference and avoid `&&`, so they parse the same whatever the policy format. Tests check them only as rendered text; the first DEV apply is their real test.
- The Event Hubs logger uses APIM's system identity unless `llm.audit.identity_client_id` names a user-assigned identity (azurerm docs: omitting it selects the system identity).
- Anthropic-schema token policies need a v2 tier (G1).
- The M0 spike found Entra may need each MCP server's full URL as an identifier URI (G7). If confirmed, per-server paths need either one identifier URI per server or a single aggregated MCP path; see plan §12.
