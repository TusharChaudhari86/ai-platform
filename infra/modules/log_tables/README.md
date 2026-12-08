# Module: log_tables

The AI platform's log tables in a Log Analytics workspace, the KQL functions that dashboards query instead of the tables, and the usage workbook (logging plan, sections 5 and 7).

## What it creates

- One custom table per entry of the `log_schema` module (Analytics plan; retention from the workspace unless `retention_days` is set).
- One saved function per file in `functions/` (file name = function alias). They deduplicate by `EventId` (delivery is at least once), join mcp-gateway calls to APIM requests by `CorrelationId`, and add cost from `model_prices`:

| Function | Returns |
|---|---|
| `AiplatRequests()` | APIM requests with the gateway call they led to |
| `AiplatAuthentication()` | Authentication outcomes at APIM and mcp-gateway |
| `AiplatAuthorization()` | Authorization decisions at both enforcement points |
| `AiplatTokenUsage()` | LLM calls with token counts and estimated cost |
| `AiplatMcpUsage()` | MCP requests with method, tool, class and verdicts |
| `AiplatEvidence()` | Gateway calls with their evidence blobs and `Complete` |
| `AiplatAccessChanges()` | Access group changes and Activity Log changes |
| `AiplatPipelineHealth()` | log-ingest throughput, lag and errors |
| `AiplatReconciliation()` | APIM requests without an edge event |
| `AiplatModelPrices()` | The price table (empty without `model_prices`) |

- With `workbook` set: the "AI platform usage" workbook, one tab per question (overview, token usage, authentication, authorization, MCP usage, evidence, access changes, pipeline health), filtered by time range and environment.

Used by: `zone/shared`.

## Test

```bash
# from infra/
scripts/check.sh test modules/log_tables
```

Tests use a mocked provider: no Azure sign-in, nothing is created.
