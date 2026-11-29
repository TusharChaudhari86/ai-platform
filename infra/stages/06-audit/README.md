# Stage 6: audit pipeline

**Status:** planned. The code is written after stage 5 is applied and checked; names and settings below are the intended design and may change then.

Creates where audit events go (plan D7): Event Hubs for the stream, and a storage account for the outbox and long-term evidence. Capture and immutability are configured in stage 12.

| Resource | Name in DEV | Group | Notes |
|---|---|---|---|
| Event Hubs namespace | `evhns-aiplat-dev-eus-tdc` | `rg-aiplat-dev-eus` | Standard, 1 throughput unit (about USD 22 a month) |
| Event hub | `mcp-exchanges` | — | Every MCP request and response from `mcp-gateway` |
| Event hub | `llm-requests` | — | APIM logger for the LLM path |
| Storage account | `staiplatdevevtdc` | `rg-aiplat-dev-eus` | LRS in DEV |
| Container | `outbox` | — | Events `mcp-gateway` could not send yet, replayed in write order |
| Container | `evidence` | — | Event Hubs Capture target; made immutable in stage 12 |

## Settings

- Event Hubs: local (SAS) authentication off, TLS 1.2, public access off, 2 partitions and 1-day retention per hub in DEV.
- Storage: account keys and SAS off, no anonymous access, TLS 1.2, public access off, versioning and soft delete on.

## Depends on

Stage 1. Providers `Microsoft.EventHub` and `Microsoft.Storage` registered.

## Decide at this stage

| Input | Default |
|---|---|
| Event Hubs tier | Standard in DEV (plan D11), Premium in production |
| Hub retention | 1 day in DEV |
