# AI Platform | Usage, Authentication and Authorization Logging Plan

**Revision:** 2.2 (2026-12-08): evidence (user input, model and MCP output) written to blob through Event Hubs by the consumer (L13, L14). 2.1: no new hub; log events share the two existing hubs (L1, L2). 2.0 replaced 1.0, kept at [logging-plan.v1.md](logging-plan.v1.md).
**Status:** Built and running in DEV (2026-12-08). End-to-end test `stacks/env/gateway/test-logging.py dev` passes; section 13 lists what was verified and what changed during the build.
**Scope:** DEV in the nonprod zone, inside the existing platform ([ai_platform_plan.md](ai_platform_plan.md), D1 to D26). Terraform in this repository; producer and consumer code in the `mcp-gateway` repository.

## 0. Goal

Every request through the platform leaves structured, queryable records that a dashboard can be built on, without reading raw prompts or tool payloads. The dashboards must answer:

| Question | Log type |
|---|---|
| Who used which model or MCP server, when, how often, with what result and latency? | Usage |
| How many tokens did each app, user, model and day consume (input, cached, output, reasoning), and what did it cost? | Token usage |
| Who failed to authenticate, why (expired, wrong audience, bad signature), and did the token exchange with Entra fail? | Authentication |
| Which request was refused, by which rule (scope, app role, access group, kill switch, block list, rate or token limit, gateway policy), at which enforcement point? | Authorization |
| Who changed access (group membership, onboarding, kill switch, role assignments)? | Access change (admin audit) |
| What exactly did the user send, and what did the model or MCP server return? | Evidence (blob) |
| Is the log pipeline itself complete and current? | Pipeline health |

Evidence is the full user input (prompt, tool arguments) and the full output (model completion, MCP tool result) of every exchange through `mcp-gateway`, stored as JSON in the immutable `evidence` blob container after passing through Event Hubs (L13). Dashboards see only its metadata (hash, size, blob name), never the content.

Out of scope: container stdout logs (deferred, L9), production build-out (section 11).

## 1. Decisions

| # | Decision |
|---|---|
| L1 | **No new hub: the existing namespace and hubs carry the log events.** `evhns-aiplat-dev-eus` stays Standard, 1 throughput unit. Events go by path: LLM edge and LLM gateway call events to `evh-llm-requests` (where APIM's `llm-audit` logger already writes), MCP edge and MCP gateway call events to `evh-mcp-exchanges`, access-change events to `evh-llm-requests`. DEV retention on both hubs goes from 1 to **7 days** (free on Standard), so a stopped cluster does not lose events. |
| L2 | **Log events and capture events share the hubs, told apart by `type`.** Capture events (D7) become CloudEvents too: `com.aiplat.capture.request.v1`, `.response.v1`, `.refused.v1`. The consumer routes by `type`: log types to Log Analytics, capture types to evidence blobs (L13), anything else to quarantine. No prompt, completion, tool argument, tool result, token or `Authorization` header is ever put in a log event, and the consumer rejects any log `data` field its schema does not list. The consumer handles raw content by design, so it is held to the access rules of an evidence writer (section 8). |
| L3 | **Consumer `log-ingest` runs on AKS** as a one-replica Deployment in the `mcp-gateway` repository (third image, next to `gateway` and `platform_tools`). New consumer group `log-ingest` on **both** existing hubs (free; the operators' Audit tab keeps `$Default`); blob checkpoints; writes to Log Analytics with the Logs Ingestion API through a Direct DCR (no Data Collection Endpoint needed). Own workload identity. |
| L4 | **APIM emits exactly one edge event per request** (`com.aiplat.edge.request.v1`) for both the LLM and MCP APIs, from a shared policy fragment called at every exit: before each `return-response`, at the end of `outbound`, and in `on-error`. A variable guard stops a second emit. The event carries authentication, exchange, authorization and (LLM) token usage. **APIM is the source of truth for token usage**, because it sees every LLM request on both the direct and the gateway path, including requests refused before the model. |
| L5 | **`mcp-gateway` emits one call event per call** (`com.aiplat.gateway.call.v1`) to the hub of its path (the one it already captures to), after the response or refusal: target, MCP method and tool, read or write class, each step's verdict, policy finding counts (never content), redaction count, upstream status and usage, latency, and where the capture went. Best effort with outbox fallback; it never blocks the call (the capture itself stays fail-closed, D7). Event IDs become UUIDs; `correlationid` carries APIM's request ID. |
| L6 | **Identity fields:** app ID (`azp`/`appid`), user object ID (`oid`), tenant ID, token kind (user or app). The user principal name and client IP are recorded only when `log_user_upn` and `log_client_ip` are on (on in DEV, decided per environment). |
| L7 | **Access changes:** `grant_access.py` emits `com.aiplat.access.change.v1` for every add and remove (operator oid, group, member, reason). Kill-switch named values, role assignments and Terraform applies come from the **Azure Activity Log** (subscription diagnostic setting into the zone workspace; ingestion is free). |
| L8 | **Entra logs are optional** behind `entra_logs_enabled`. Sign-in logs need Entra ID P1 or P2 (about USD 6 per user per month). With it: `SigninLogs`, `NonInteractiveUserSignInLogs`, `ServicePrincipalSignInLogs`, `ManagedIdentitySignInLogs`, `AuditLogs` go straight to the workspace through Entra's diagnostic setting, the only direct path (Entra cannot write to an Event Hub without a connection string). Without a licence, SSO sign-in failures are visible only in the Entra portal. |
| L9 | **Container stdout logs deferred.** Not needed for usage dashboards. When needed: Container Insights `ContainerLogV2` filtered to the platform namespaces, on the Basic table plan, direct to the workspace (an accepted exception to "through Event Hubs"), within the daily cap. Fluent Bit and a Log Publisher only if the Event Hubs rule must hold for container logs. |
| L10 | **Dashboard contract = saved KQL functions** in the zone workspace: `AiplatRequests()`, `AiplatAuthentication()`, `AiplatAuthorization()`, `AiplatTokenUsage()`, `AiplatMcpUsage()`, `AiplatAccessChanges()`, `AiplatPipelineHealth()`. They deduplicate by `EventId`, join names and prices, and hide table layout. Workbooks, Grafana or Power BI query only these. |
| L11 | **Cost** is computed at query time by `AiplatModelPrices()`, a function generated from `model_prices` in zone values (USD per million input, cached-input and output tokens). A price change re-prices history; prices are estimates, not the bill. |
| L12 | **Dashboards are Azure Monitor Workbooks** in Terraform (free). |
| L13 | **Evidence path: gateway, then Event Hubs, then the consumer, then blob.** The gateway already records the request before any check and the response before returning it (D7, fail-closed). The consumer writes each capture event as one JSON blob into the immutable `evidence` container, `<env>/<api>/<target>/YYYY/MM/DD/<correlationid>/<phase>-<eventid>.json`, with a create-only condition (`If-None-Match: *`), so a replay never overwrites; a 409 on an existing blob with the same SHA-256 counts as done. It checks the SHA-256 the gateway put in the event, then writes one `AiplatEvidence_CL` row (blob name, hash, size, phase, correlation ID; no content) so dashboards can show completeness. Checkpoint only after both. Payloads above the event limit already go to the `outbox` blob with a pointer (`payload_blob`); the consumer copies that blob into `evidence` and checks its hash. **Event Hubs Capture stays off**: it costs about USD 73 a month in DEV, writes Avro files per partition and time window (not per exchange) and would archive the log events as well. The module keeps it as an option. |
| L14 | **Outbox replay.** When the hub refuses an event, the gateway writes it to `outbox` (D7). The consumer lists `outbox` every minute, sends each event to its hub in write order, and deletes the blob only after the hub accepts it. Evidence then follows the normal path (L13), so nothing reaches `evidence` without passing through Event Hubs. |
| L15 | **What evidence holds.** The request as the caller sent it (before any policy check) and the response as the model or MCP server returned it (before redaction), plus the redaction count; a refused call has a refusal record instead of a response. The redacted answer the caller received is not stored a second time; it can be rebuilt from the raw response and the policy version. Evidence exists only for traffic through `mcp-gateway`: in DEV the `echo` stand-in and environments without `mcp_gateway_url` (direct LLM path) have edge events but no evidence. |

## 2. Architecture

```mermaid
flowchart LR
    U[Users, apps, SSO frontends] --> A[APIM: LLM and MCP APIs]
    A -- edge event, one per request --> H[(existing hubs, 7 days: evh-llm-requests, evh-mcp-exchanges)]
    A --> G[mcp-gateway on AKS]
    G -- full request and response, D7 --> H
    G -- call event, one per call --> H
    O[grant_access.py] -- access change --> H
    G -- hub refused --> X[(blob outbox)]
    X -- replay, L14 --> I
    I -- resend --> H
    H -- consumer group log-ingest, routes by type --> I[log-ingest on AKS]
    I -- capture events, create-only, L13 --> E[(blob evidence, immutable)]
    I -- log events and evidence metadata, Logs Ingestion API, Direct DCR --> W[(Log Analytics, zone workspace)]
    I -- schema rejects --> Q[(blob log-quarantine)]
    AL[Azure Activity Log] --> W
    EN[Entra sign-in and audit logs, P1 only] -.-> W
    W --> F[KQL functions] --> D[Workbooks]
```

### Envelope

CloudEvents 1.0, structured JSON. Required on every event: `specversion`, `id` (new UUID per event, stable across retries of that event), `source`, `type`, `time` (UTC), `correlationid` (APIM's `context.RequestId`, sent to the gateway as `x-correlation-id`), `environment`, `data`. Optional: `traceparent` when present. Extension names are lowercase letters only (CloudEvents rule).

| Source | Types |
|---|---|
| `/aiplat/<env>/apim` | `com.aiplat.edge.request.v1` |
| `/aiplat/<env>/mcp-gateway` | `com.aiplat.gateway.call.v1`, `com.aiplat.capture.request.v1`, `com.aiplat.capture.response.v1`, `com.aiplat.capture.refused.v1` |
| `/aiplat/<env>/grant-access` | `com.aiplat.access.change.v1` |

JSON Schemas live in `mcp-gateway/log_ingest/schemas/`, with `additionalProperties: false` on `data`. A breaking change gets a new `.v2` type; the consumer accepts both during migration.

```json
{
  "specversion": "1.0",
  "id": "0f8e4c1a-6a53-4c0e-9d6b-3f2a8f0b7e11",
  "source": "/aiplat/dev/apim",
  "type": "com.aiplat.edge.request.v1",
  "time": "2026-12-08T10:30:00.123Z",
  "correlationid": "7d1c3a52-1f0e-4d7b-a2a4-0c6f1e9b8d20",
  "environment": "dev",
  "datacontenttype": "application/json",
  "data": {
    "api": "llm", "operation": "chat/completions", "method": "POST", "status": 200, "duration_ms": 1840,
    "auth": { "outcome": "success", "token_kind": "user", "tenant_id": "…", "app_id": "…", "user_oid": "…", "user_upn": "…" },
    "exchange": { "mode": "cached", "outcome": "success" },
    "authz": { "decision": "allow", "rule": "group-grant", "resource_type": "model", "resource": "gpt-5-mini" },
    "usage": { "model": "gpt-5-mini", "prompt_tokens": 812, "cached_tokens": 512, "completion_tokens": 240,
               "reasoning_tokens": 128, "total_tokens": 1052, "stream": false, "source": "response",
               "remaining_tokens": 0 }
  }
}
```

## 3. Event content

### 3.1 Edge event (APIM), one per request

| Group | Fields | Notes |
|---|---|---|
| Request | `api` (llm, mcp), `operation`, `server` (MCP), `method`, `status`, `duration_ms` (`context.Elapsed`), `client_ip` (L6) | Path without query string. |
| Authentication | `outcome` (success, failure, not_evaluated), `failure_reason`, `token_kind`, `tenant_id`, `app_id`, `user_oid`, `user_upn` (L6) | `failure_reason` is APIM's `context.LastError.Reason` (for example `TokenExpired`, `TokenAudienceNotAllowed`, `TokenSignatureInvalid`, `TokenNotPresent`). `not_evaluated` when the global kill switch answered first. |
| Token exchange (D22) | `mode` (new, cached, none), `outcome`, `entra_error_code` | Error code only, never Entra's message. |
| Authorization | `decision` (allow, deny), `rule`, `resource_type`, `resource` | Rules: `killswitch-global`, `scope-or-role`, `blocklist`, `group-overage`, `group-grant`, `app-role`, `rate-limit` (MCP calls per minute), `token-limit` (LLM), `exchange-refused`. On allow, the rule that granted (`group-grant` or `app-role`). |
| Token usage (LLM) | `model`, `prompt_tokens`, `cached_tokens` (`prompt_tokens_details.cached_tokens`), `completion_tokens`, `reasoning_tokens` (`completion_tokens_details.reasoning_tokens`), `total_tokens`, `stream`, `source` (response, missing), `remaining_tokens` | Embeddings have only `prompt_tokens`. Absent on refusals before the model. |

### 3.2 Gateway call event (mcp-gateway), one per call

`api`, `target` (server or model), `mcp_method`, `tool`, `tool_class` (read, write, unknown, D12), `caller_kind`, `app_id`, `user_oid`, `outcome` (allow, deny, error), `deny_step` and `deny_status` (capture, killswitch, access, policy, upstream), `steps` (the `x-gov-steps` verdicts as an object), `policy_findings` (counts per category, for example `{"secret": 1, "blocked_phrase": 0}`), `redactions`, `policy_engine` (ok, fail-open, fail-closed), `upstream_status`, LLM `usage` as in 3.1, `duration_ms`, `capture_to` (hub, outbox).

### 3.3 Capture events (mcp-gateway), evidence

| Type | `data` |
|---|---|
| `capture.request.v1` | `api`, `target`, `app_id`, `user_oid`, `payload` (request body: prompt messages or the JSON-RPC message with tool arguments), `payload_sha256`, `payload_bytes`, or `payload_blob` instead of `payload` when it went to the outbox |
| `capture.response.v1` | as above, plus `status`, `redactions`; `payload` is the model completion or the MCP server's messages, unredacted |
| `capture.refused.v1` | `api`, `target`, `step`, `status`, `reason` (no payload) |

The hash is over the canonical JSON of `payload` (sorted keys, no spaces). Caller identity in a request event is the one APIM vouched for (`x-client-app`), since the server token is checked after capture (D26 step order); the response event carries the verified caller.

### 3.4 Access change event (grant_access.py)

`action` (add, remove), `group_name`, `group_id`, `member_oid`, `member_upn`, `operator_oid` (from the operator's Azure CLI sign-in), `reason` (required argument, such as a ticket ID), `result` (success, failure, no-op).

## 4. Producer changes

### 4.1 APIM (this repository, `gateway` stack)

1. New module `apim_logging`: two loggers with APIM's managed identity, the existing `llm-audit` (to `evh-llm-requests`, moved out of `apim_llm_api`) and a new `mcp-audit` (to `evh-mcp-exchanges`); and policy fragment `aiplat-emit-edge-event`. `logger-id` cannot be an expression, so the fragment picks the logger with a `choose` on the `api` variable. It builds the envelope from context variables (`authOutcome`, `authzRule`, `resource` and so on, read with defaults so a missing variable never throws) and returns at once if `edgeEventSent` is set. APIM needs `Data Sender` on `evh-mcp-exchanges` as well.
2. Both `llm.xml.tftpl` and `mcp.xml.tftpl`: set the authorization variables and include the fragment before every `return-response`; include it at the end of `outbound` (with usage on the LLM API) and in `on-error`. In `on-error`, take `failure_reason` from `context.LastError` when `Source` is the token validation policy, and the rule from `rate-limit` or `token-limit` sources.
3. LLM usage is read from the response body only when the response is JSON and not streamed (`stream: true` in the request). For the direct path, a later change can set `stream_options.include_usage` and parse the final SSE chunk; in DEV the gateway refuses streaming.
4. Replace the old untyped `log-to-eventhub` blocks in the LLM policy with the fragment, so every APIM event on the hub is a typed CloudEvent.
5. `log_user_upn` and `log_client_ip` are gateway-stack variables passed into the template.

### 4.2 mcp-gateway (repository `mcp-gateway`)

1. Event IDs: a new UUID per recorded event; the correlation ID goes in `correlationid`. Capture events get the CloudEvents envelope and types of 3.3, plus `payload_sha256` and `payload_bytes`. Outbox blob names become `<hub>/<YYYY/MM/DD>/<timestamp>-<eventid>.json`, so the replayer can keep write order.
2. `CallEvent` built at the end of `handle` in `mcp_path.py` and `llm_path.py`, and in `record_refusal`; sent to `call.hub` (the path's existing hub, no new setting) through the existing `Recorder` (hub, then outbox), but errors are logged and swallowed. Tool name and class come from the existing `tools/call` parsing and `readOnlyHint` cache.
3. Policy returns finding counts per category, not only refuse or redact.
4. No new rights: the gateway already sends to both hubs.

### 4.3 grant_access.py (this repository, `identity` stack)

Sends the access-change event after each Graph call, with the operator's Azure CLI credential. A send failure prints a warning and is retried from a local spool file on the next run; it never undoes the membership change. Sent to `evh-llm-requests`. Operators get `Data Sender` on that hub (their IPs are already admitted, D21).

## 5. Consumer and storage

### 5.1 log-ingest (repository `mcp-gateway`)

- One `EventProcessorClient` (async) per hub, both on consumer group `log-ingest`, blob checkpoint store in container `log-checkpoints`, workload identity.
- For each batch, route by `type`: capture types to the evidence writer (L13), log types to Log Analytics (below), anything else to quarantine. Never write payload content to the consumer's own logs.
- Evidence writer: verify the hash, write the blob create-only, copy outbox-pointer payloads, then add the `AiplatEvidence_CL` row. A blob write failure stops the partition (no checkpoint) and retries, since skipping would lose evidence.
- Outbox replayer (L14): a separate loop every minute; at most one replica holds a blob lease on `log-checkpoints/outbox.lock` so two replicas never resend the same event (duplicates would still be harmless).
- For log events: check `source` against the allowed `type` list, validate against the JSON Schema, flatten `data` to the table's columns, map `time` to `TimeGenerated`, add `AppName` and `AppOwner` from the apps file (mounted ConfigMap rendered from the onboarding stack's outputs; unknown app IDs keep a blank name).
- Invalid events go to blob container `log-quarantine` (one file per event, with the reason), then count as processed.
- Valid events go to the Logs Ingestion API in batches per stream. Checkpoint only after every row of the batch is accepted or quarantined. On ingestion failure: retry with backoff, no checkpoint, so the hub replays (7-day retention).
- Delivery is at least once; duplicates are removed by `EventId` in the KQL functions.
- Every minute it writes one `AiplatPipeline_CL` row per hub and partition: events read, evidence written, logs ingested, quarantined, outbox replayed, lag in seconds, last error class.
- It reads every capture event (up to 900 KB each), so it shares the hub's 1 throughput unit of egress (2 MB/s) with the operators' reader; ample at DEV volume.
- Resources: requests 50m CPU and 128 Mi; fits on the single DEV node.

### 5.2 Tables (zone workspace, Analytics plan, workspace retention 30 days)

| Table | From | Key columns |
|---|---|---|
| `AiplatEdge_CL` | edge events | `TimeGenerated`, `EventId`, `CorrelationId`, `Environment`, `Api`, `Operation`, `Server`, `Status`, `DurationMs`, `ClientIp`, `AuthOutcome`, `AuthFailureReason`, `TokenKind`, `TenantId`, `AppId`, `AppName`, `AppOwner`, `UserOid`, `UserUpn`, `ExchangeMode`, `ExchangeOutcome`, `EntraErrorCode`, `AuthzDecision`, `AuthzRule`, `ResourceType`, `Resource`, `Model`, `PromptTokens`, `CachedTokens`, `CompletionTokens`, `ReasoningTokens`, `TotalTokens`, `Stream`, `UsageSource`, `RemainingTokens` |
| `AiplatGateway_CL` | gateway call events | `TimeGenerated`, `EventId`, `CorrelationId`, `Environment`, `Api`, `Target`, `McpMethod`, `Tool`, `ToolClass`, `CallerKind`, `AppId`, `AppName`, `UserOid`, `Outcome`, `DenyStep`, `DenyStatus`, `Steps` (dynamic), `PolicyFindings` (dynamic), `Redactions`, `PolicyEngine`, `UpstreamStatus`, token columns as above, `DurationMs`, `CaptureTo` |
| `AiplatAccessChange_CL` | access-change events | `TimeGenerated`, `EventId`, `Environment`, `Action`, `GroupName`, `GroupId`, `MemberOid`, `MemberUpn`, `OperatorOid`, `Reason`, `Result` |
| `AiplatEvidence_CL` | evidence writer | `TimeGenerated`, `EventId`, `CorrelationId`, `Environment`, `Api`, `Target`, `Phase` (request, response, refused), `AppId`, `UserOid`, `Status`, `BlobName`, `Sha256`, `Bytes`, `ViaOutbox` |
| `AiplatPipeline_CL` | log-ingest itself | `TimeGenerated`, `Instance`, `Hub`, `Partition`, `EventsRead`, `EvidenceWritten`, `OutboxReplayed`, `EventsIngested`, `EventsQuarantined`, `LagSeconds`, `LastError` |
| `AzureActivity` | Activity Log | built-in |
| `SigninLogs` and others | Entra (L8) | built-in, only with P1 |

`Environment` is a column because the workspace is shared by the zone's environments (D16).

### 5.3 KQL functions (L10)

| Function | Returns |
|---|---|
| `AiplatRequests()` | `AiplatEdge_CL` deduplicated by `EventId` (`summarize arg_max(TimeGenerated, *) by EventId`), joined to the gateway event on `CorrelationId` |
| `AiplatAuthentication()` | Requests with auth and exchange columns; failures and successes |
| `AiplatAuthorization()` | Union of edge and gateway decisions with `EnforcementPoint` (apim, gateway), `Rule`, `Resource`, `Decision` |
| `AiplatTokenUsage()` | LLM requests with token columns, joined to `AiplatModelPrices()`, adding `CostUsd` |
| `AiplatMcpUsage()` | MCP calls with server, tool, class, outcome, latency |
| `AiplatEvidence()` | Evidence rows per correlation ID with `Complete` = request present and (response or refusal) present, joined to the edge request |
| `AiplatAccessChanges()` | `AiplatAccessChange_CL` union relevant `AzureActivity` operations (named values, role assignments, APIM policies) |
| `AiplatPipelineHealth()` | Lag, quarantine, daily-cap events (`_LogOperation`), reconciliation counts |
| `AiplatModelPrices()` | `datatable` generated from `model_prices` (L11) |

## 6. Terraform changes

| Where | Change |
|---|---|
| `modules/naming` | Names (no new hub): consumer group `log-ingest`, containers `log-checkpoints` and `log-quarantine`, identity `id-aiplat-logingest-<env>-<region>`, DCR `dcr-aiplat-logs-<env>-<region>`, table names. Tests. |
| `modules/audit` | New `consumer_groups` input (created on every hub); extra private containers. Tests. |
| `stacks/env/data` | Consumer group on both hubs, checkpoint and quarantine containers, Direct DCR with one stream per custom table (pass-through transform). Lifecycle rule deleting `evidence` blobs after the retention period (the immutability policy only blocks deletion before it). |
| `environments/dev/data.tfvars` | `event_hub_retention_days = 7` (was 1; free on Standard). |
| `modules/log_tables` (new) | `azurerm_log_analytics_workspace_table_custom_log` for the four tables, `azurerm_log_analytics_saved_search` for the functions. Tests. |
| `stacks/zone/shared` | Calls `log_tables`; subscription Activity Log diagnostic setting; `azurerm_monitor_aad_diagnostic_setting` when `entra_logs_enabled`; workbooks (`azurerm_application_insights_workbook`, JSON in `modules/log_tables/workbooks/`); `model_prices` in zone values. |
| `stacks/env/aks` | log-ingest workload identity (created only when the service runs, like mcp-gateway's); `Data Receiver` and `Data Sender` (outbox replay) on both hubs (hub scope, not namespace); `Storage Blob Data Contributor` on `log-checkpoints`, `log-quarantine`, `evidence` (immutability blocks change and delete) and `outbox` (replay deletes); `Monitoring Metrics Publisher` on the DCR. |
| `modules/apim_logging` (new), `stacks/env/gateway` | Both loggers (`llm-audit` moved here, `mcp-audit` new), fragment, APIM `Data Sender` on `evh-mcp-exchanges`; both policy templates changed; policy tests assert the fragment is included before every `return-response`. |
| `stacks/env/onboarding` | Output of app ID, name, owner and kind, rendered into the log-ingest apps ConfigMap. |
| `stacks/env/identity` | `grant_access.py` event, spool and tests. |

### Cost in DEV

| Item | About, per month |
|---|---|
| Consumer group on the existing hubs, 7-day retention on Standard | USD 0 |
| log-ingest pod on the existing node | USD 0 |
| Blob checkpoints, quarantine and evidence (LRS, a few KB per exchange) | cents |
| Event Hubs Capture, not used (L13) | USD 73 avoided |
| Log Analytics ingestion: about 1.5 KB per request per table | cents at DEV volume; 100 MB a day covers about 30,000 requests |
| Activity Log ingestion | USD 0 |
| Workbooks, DCR, saved searches | USD 0 |
| Entra ID P1, only if L8 is turned on | about USD 6 per user |

## 7. Dashboards (workbooks)

1. **Overview:** requests, error rate, tokens and estimated cost today and over 30 days; top apps and users; filters for environment, app, user, model, server and time.
2. **Token usage:** tokens per app, user, model and day; input, cached, output and reasoning shares; cost; token-limit 429s per caller; requests with `UsageSource = missing`.
3. **Authentication:** failures by reason, app and hour; exchange failures by Entra code; failure bursts per client IP; Entra sign-ins when L8 is on.
4. **Authorization:** denials by rule, resource, app and user, split by enforcement point; kill-switch and block-list hits; access-group or role gaps (who asked for what they lack).
5. **MCP usage:** calls per server and tool; read and write share; policy blocks and redactions; D12 fail-open and fail-closed; latency p50 and p95.
6. **Evidence:** exchanges with complete, incomplete or missing evidence; outbox replays; blob name per correlation ID for lookup (content is read from storage, not the dashboard).
7. **Access changes:** membership adds and removes, kill-switch and role changes, by operator.
8. **Pipeline health:** consumer lag, quarantine count, daily cap reached, reconciliation (below).

## 8. Security and privacy

- Never logged: tokens, `Authorization` headers, the exchange assertion, Entra error messages, prompts, completions, tool arguments or results. Schemas with `additionalProperties: false` and the quarantine make an accidental field visible, not silently stored.
- Identities: Entra only; local auth stays off on Event Hubs, storage and the workspace. log-ingest handles raw exchanges by design (L13): it gets rights on the two hubs and four containers only, runs in its own namespace and service account, and never writes content to its own logs or to Log Analytics.
- Evidence is the most sensitive data in the platform: unredacted prompts, completions and tool results, which can hold PII and secrets the policy redacted from the caller's answer. Only `log-ingest` writes it; reading it needs `Storage Blob Data Reader` on `evidence`, granted to nobody by default. The evidence account's firewall admits no IP, so an operator reads it only after both an IP rule and the reader role are added (section 12, item 9).
- Raw content also sits on the hubs for their retention: 7 days in DEV after L1, readable by any `Data Receiver` (log-ingest and the operators' Audit tab).
- `user_upn` and `client_ip` are personal data: on in DEV, set per environment (L6).
- Token-trace headers (DEV only) are response headers and never enter the logs.

## 9. Reliability and completeness

| Risk | Handling |
|---|---|
| APIM `log-to-eventhub` is fire-and-forget | Reconcile `AiplatEdge_CL` against APIM `GatewayLogs` (already sent to the workspace) by request ID per hour; missing IDs show on the health page. Lossless APIM audit is a production question (section 11). |
| Consumer down (AKS stopped) | Hub keeps 7 days; on start the consumer replays from its checkpoint. Lag tile. |
| Log Analytics outage or rejection | No checkpoint, retry; hub replays. |
| Daily cap reached | Ingestion stops without error: cap tile from `_LogOperation`; alert in environments with alerts on. |
| Duplicates (retries, replays) | Deduplicated by `EventId` in the functions. |
| Hub refuses the gateway's call event | Call event goes to the outbox; capture behaviour unchanged. |
| Evidence blob write fails | No checkpoint, retry; the partition waits rather than skip. Lag tile shows it. |
| Event replayed after its blob was written | Create-only write returns 409; same hash counts as done, a different hash is quarantined and alerted (tampering or a bug). |
| Hub down, gateway uses the outbox | Replayer resends when the hub is back (L14); `ViaOutbox` marks those rows. |
| Exchange with no evidence | `AiplatEvidence()` flags any gateway call without request and response (or refusal). |
| Schema drift | Quarantine count above zero shows on the health page. |

Alerts (off in DEV, per the existing `alerts_enabled`): consumer lag above 1 hour, quarantine above 0, daily cap reached, reconciliation gap, Event Hubs throttling (exists).

## 10. Build order and acceptance

| Phase | Work | Done when |
|---|---|---|
| 0. Spike (half a day) | In DEV: confirm that `return-response` skips `outbound` and `on-error`; that token-validation failures and `azure-openai-token-limit` and `rate-limit-by-key` 429s reach `on-error` with the expected `LastError` fields; that a Direct DCR accepts rows from a pod; that the custom-table resource creates the tables. | Findings recorded here; L4 adjusted if a path behaves differently. |
| 1. Contract and infrastructure | Schemas; naming, audit, log_tables, data, shared and aks changes. | `infra/scripts/check.sh all` passes; tables, hub, DCR, identities exist. |
| 2. APIM edge events and consumer | Fragment and both policies; log-ingest; Overview, Token usage, Authentication and Authorization workbooks. | `test-logging.sh` (new, in `stacks/env/gateway`) runs: valid user call, valid app call, expired token, wrong audience, missing scope, ungranted model, blocked app, kill switch, token limit, exchange refusal, MCP allowed, MCP rate limit. Each produces exactly one `AiplatEdge_CL` row with the expected outcome, rule and token counts, within 10 minutes. No token or prompt text in any row. |
| 3. Gateway call events | Gateway changes; MCP usage workbook; reconciliation. | Every gateway call has one `AiplatGateway_CL` row joined to its edge row; gateway and APIM token totals agree; a hub that refuses sends call events to the outbox and the call still succeeds; capture events are counted as skipped, and none appear in any table. |
| 3b. Evidence | Typed capture events in the gateway; evidence writer and outbox replayer in log-ingest; lifecycle rule; Evidence workbook. | For an LLM call, an allowed MCP tool call and a policy-refused call: the expected blobs exist with matching hashes, one `AiplatEvidence_CL` row each, `Complete` true. Overwriting an evidence blob fails. Blocking the gateway's hub access sends captures to `outbox`; restoring it replays them and the evidence appears with `ViaOutbox`. A payload over 900 KB arrives through the outbox pointer. No payload text in any table or consumer log line. |
| 4. Admin audit and health | `grant_access.py` events, Activity Log, Entra (if licensed), access-change and health workbooks. | An add and a remove appear with operator and reason; a kill-switch change appears from `AzureActivity`; stopping AKS for an hour then starting it shows lag recovering to zero with no gaps. |
| 5. Deferred | Container logs (L9), direct-path streaming usage. | When needed. |

## 11. Before production

Premium Event Hubs with private endpoints and Azure Monitor Private Link Scope (D10); a separate metadata-only hub and separate evidence and log consumers, so the dashboard path cannot read raw exchanges (L2); locked evidence immutability with the retention compliance sets; evidence for the direct LLM path or a rule that every environment uses the gateway (L15); partition count sized to volume; table retention and archive per compliance; locked immutability for evidence; Entra ID P1 for sign-in logs; a decision on whether fire-and-forget APIM logging is acceptable for authentication audit or whether the gateway (which acknowledges writes) becomes the audit record of record; UPN and IP collection approved by privacy; alerts on.

## 12. Decisions taken on the open questions (2026-12-08)

| # | Question | Decision |
|---|---|---|
| 1 | Entra sign-in logs (L8) | Off in DEV: `entra_logs_enabled = false`, no P1 licence. SSO sign-in failures stay visible only in the Entra portal. Code is written so a licensed environment turns it on. |
| 2 | User identity in logs (L6) | Object ID, user principal name and client IP, all on in DEV (`log_user_upn = true`, `log_client_ip = true`). Decided again per environment. |
| 3 | Model prices (L11) | Cost left out for now: `model_prices` stays empty, so `CostUsd` is blank and the cost tiles say so. Added when real prices are supplied; no estimated values go in tfvars. |
| 4 | Container stdout logs (L9) | Deferred. |
| 5 | Consumer hosting (L3) | AKS Deployment `log-ingest`, no Azure Function. |
| 6 | Dashboard tool (L12) | Azure Monitor Workbooks. |
| 7 | Evidence retention | Unchanged in DEV: `evidence_retention_days = 1`, unlocked, with a lifecycle rule deleting evidence blobs after 1 day. |
| 8 | Evidence content (L15) | Raw request and raw response (plus the redaction count) only; the redacted answer is not stored again. |
| 9 | Evidence readers | Nobody by default: no operator IP on the evidence firewall, no `Storage Blob Data Reader` grant. Added deliberately when someone must inspect evidence. |
| 10 | `echo` stand-in (L15) | Accepted gap: `echo` keeps bypassing the gateway and has edge events but no evidence. It is due for removal (main plan, section 8). |

## 13. Build record (2026-12-08)

**Phase 0 findings.** In DEV: `return-response` runs neither `outbound` nor `on-error` (confirmed; hence the fragment before every refusal). A missing or bad token reaches `on-error` with source `validate-azure-ad-token` (reason `TokenNotPresent`, or the message, for example `Invalid JWT.`). `rate-limit-by-key` and `azure-openai-token-limit` 429s both reach `on-error` and are logged with rules `rate-limit` and `token-limit`.

**Changes from the design above.**
- `TenantId` is a reserved column in Log Analytics (dropped silently from a custom table, which then made the DCR invalid): the column is `EntraTenantId`. The `log_schema` tests now refuse reserved names.
- log-ingest runs in the `mcp-gateway` namespace with its own service account and identity (`id-aiplat-logingest-dev-eus`), not its own namespace; a network policy admits no ingress at all.
- Outbox layout: `pending/<hub>/<date>/<nanoseconds>-<event id>.json` for events waiting for replay, `payloads/<hub>/<date>/<event id>.json` for oversized payloads; log-ingest deletes a payload blob only after the whole batch is written, so a retried batch can read it again.
- On first start (no checkpoint) log-ingest begins at the newest event: older events on the hubs predate the contract.
- App names come from the onboarding stack's `apps` output (now with `owner` and `kind`), rendered into a ConfigMap at deploy time.
- `AiplatReconciliation()` counts only requests after the first edge event.
- Every LLM refusal now returns `x-correlation-id`, so a caller can quote it.

**Verified end to end in DEV** (`test-logging.py`, 14 checks): allowed LLM call with prompt, cached, completion, reasoning and total tokens and the remaining token budget; missing, malformed and wrong-audience tokens (401, with reason); a model the app has no role for (403, `app-role`); MCP `tools/list` and a read tool through mcp-gateway with complete evidence; a secret in tool arguments (gateway policy deny, finding counted, no text stored); the echo stand-in (edge event only); APIM rate limit and token limit (429); the global kill switch (503, `not_evaluated`); an access-change event from `grant_access.py`; exactly one edge event per request; no prompt, answer or secret text in any table. All 35 workbook queries run. Reconciliation: no APIM request without an edge event.

**Covered by unit tests only, not yet exercised live:** outbox replay after a hub outage, oversized payloads through the outbox, evidence tamper detection, ingestion retries, user (delegated) calls with access groups (`group-grant`, needs an interactive sign-in), and the exchange-refused path.

**Where the code is.** ai_platform: `modules/log_schema`, `log_tables` (functions in `functions/`, workbook in `workbook.tf`), `log_dcr`, `apim_logging`; changes in `naming`, `audit`, `apim_llm_api`, `apim_mcp_api`, `app_onboarding`, the `shared`, `data`, `aks`, `gateway` and `identity` stacks; `stacks/env/gateway/test-logging.py`. mcp-gateway: `gateway/events.py` and the capture changes, `log_ingest/`, `log-ingest.Dockerfile`, `deploy/render.py`, `deploy/deploy.sh`.

## References

- [CloudEvents 1.0](https://github.com/cloudevents/spec/blob/v1.0.2/cloudevents/spec.md) · [W3C Trace Context](https://www.w3.org/TR/trace-context/)
- [APIM log-to-eventhub](https://learn.microsoft.com/en-us/azure/api-management/log-to-eventhub-policy) · [APIM error handling and LastError](https://learn.microsoft.com/en-us/azure/api-management/api-management-error-handling-policies) · [APIM return-response](https://learn.microsoft.com/en-us/azure/api-management/return-response-policy) · [APIM policy fragments](https://learn.microsoft.com/en-us/azure/api-management/policy-fragments) · [azure-openai-token-limit](https://learn.microsoft.com/en-us/azure/api-management/azure-openai-token-limit-policy)
- [Event Hubs tiers and quotas](https://learn.microsoft.com/en-us/azure/event-hubs/event-hubs-quotas) · [Event Hubs network security](https://learn.microsoft.com/en-us/azure/event-hubs/network-security)
- [Logs Ingestion API](https://learn.microsoft.com/en-us/azure/azure-monitor/logs/logs-ingestion-api-overview) · [Daily cap](https://learn.microsoft.com/en-us/azure/azure-monitor/logs/daily-cap)
- [Entra sign-in log export and licensing](https://learn.microsoft.com/en-us/entra/identity/monitoring-health/howto-configure-diagnostic-settings)
- [Azure OpenAI usage fields](https://learn.microsoft.com/en-us/azure/ai-foundry/openai/reference)
