# Module: log_schema

The columns of the platform's log tables (logging plan, section 5.2). No resources: the zone stack creates the tables from this output and each environment's data collection rule declares its input streams from it, so tables and streams cannot drift apart.

| Key | Table | One row per |
|---|---|---|
| `edge` | `AiplatEdge_CL` | APIM request: authentication, token exchange, authorization, token usage |
| `gateway` | `AiplatGateway_CL` | mcp-gateway call: step verdicts, tool, policy findings, token usage |
| `evidence` | `AiplatEvidence_CL` | evidence blob: name, hash, size (never content) |
| `access_change` | `AiplatAccessChange_CL` | access group membership change |
| `pipeline` | `AiplatPipeline_CL` | log-ingest health, per hub and partition per minute |

The log-ingest consumer (repository `mcp-gateway`) writes rows with exactly these column names; a column the stream does not declare is dropped by Azure Monitor without an error, so change both together.

Used by: `zone/shared` (tables), `env/data` (DCR).

## Test

```bash
# from infra/
scripts/check.sh test modules/log_schema
```
