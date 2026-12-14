# AI Platform Governance Events

**Platform and infrastructure boundary events | CloudEvents 1.0 | v1.4 draft | Blob-first consumption**

## Scope

The AI Platform collects governance telemetry, not agent execution telemetry. All normalized governance events, including authentication successes and failures, authorization allow/deny decisions, request/response payload evidence, usage, policy and security events, are published to Event Hubs and persisted to Blob Storage by a dedicated Governance Persistence Service. Blob Storage is the authoritative source for downstream governance consumers. Event Hubs is the ingestion and transport backbone, not a direct source for business analytics or compliance consumers. The purpose is to establish who accessed which AI capability, whether access was permitted, what usage occurred, what evidence exists, and whether governance controls worked.

| Domain | What is captured |
| --- | --- |
| Authentication | Identity, client, token validation, sign-in and token exchange outcome |
| Authorization | Access decision for model or MCP resource, entitlement, policy and denial reason |
| Usage | Requests, model/provider, tokens, available costs, latency and aggregate consumption |
| Prompt and response evidence | Approved request/response payload bytes, Blob persistence receipts, content hash, coverage and provenance |
| Security and policy | DLP, safety, policy verdict, credential access, kill switch |
| Governance operations | Policy/configuration changes, audit gaps, governance event delivery and persistence health |

**Out of scope:** Agent plans, reasoning, intermediate steps, task status, RAG retrieval, application data ingestion, evaluations and business workflow payloads. Service logs (including pod stdout/stderr, debug/error logs and generic pod lifecycle telemetry) and generic infrastructure monitoring are outside this event architecture. Only explicit governance events are published to Event Hubs; service logging remains a separate concern. MCP invocation metadata is retained only at the governed gateway boundary, never as agent task tracking.

## 1. Event capture sequence diagrams

### 1.1 Model / MCP gateway governance

```mermaid
sequenceDiagram
    autonumber
    participant C as AI Client
    participant A as APIM
    participant I as Entra ID
    participant G as AI Platform Gateway
    participant P as Access / Policy / Credentials
    participant E as Capture Service
    participant H as Azure Event Hubs
    participant M as Model / MCP Endpoint
    participant W as Governance Persistence Service
    participant B as Immutable Blob Storage
    participant D as Downstream Governance Services
    C->>A: API request
    A->>A: Validate JWT and assign trusted request ID
    A->>H: Authentication outcome (success or failure)
    H-->>A: Broker acknowledgment
    alt Authentication passed and mandatory event accepted
        opt Token exchange required
            A->>I: Exchange token
            I-->>A: Exchange result
            A->>H: Token exchange outcome
            H-->>A: Broker acknowledgment
        end
        A->>G: Verified identity context + correlation ID
        G->>E: Capture approved inbound payload / prompt
        E->>H: Publish inbound evidence event
        H-->>E: Broker acknowledgment
        E-->>G: Evidence accepted
        G->>P: Authorize resource / inspect / obtain credential
        P-->>G: Authorization and policy outcomes
        G->>E: Capture allow/deny and control decisions
        E->>H: Publish authorization and policy events
        H-->>E: Broker acknowledgment
        E-->>G: Control events accepted
        alt All mandatory controls passed
            G->>M: Governed API invocation
            M-->>G: Response + available usage
            G->>P: Inspect response
            P-->>G: Allow / block verdict
            G->>E: Capture response payload, verdict and usage
            E->>H: Publish outbound evidence and usage events
            H-->>E: Broker acknowledgment
            E-->>G: Evidence accepted
            G-->>A: Allowed result or blocked response
        else Denied or mandatory capture unavailable
            G-->>A: Deny / fail closed
        end
    else Authentication failed or audit unavailable
        Note over A,H: Reject request; capture denial without trusting unverified claims
    end
    A->>H: Request completion / denial event
    H-->>A: Broker acknowledgment
    A-->>C: Response
    Note over H,B: Independent asynchronous persistence for every accepted event
    loop Each normalized governance event
        H-->>W: Consume complete CloudEvent
        W->>W: Validate, classify and deduplicate
        W->>B: Store complete event and approved payload / evidence
        B-->>W: Confirm durable write
        W->>W: Commit checkpoint after required writes and receipts
    end
    D->>B: Discover and read committed governance records
    B-->>D: Authentication, authorization, usage, payload and evidence data
    D->>D: Compliance, security analytics, reporting and reconciliation
```

The persistence loop runs independently of API execution. The proposed inline gate is Event Hubs acceptance of mandatory evidence and control events, not Blob write completion. Failed mandatory publishing, token exchange or policy checks must stop execution; failed outbound capture must stop release. This boundary requires Risk/Compliance approval. Authentication failures are recorded without trusting unverified claims or collecting rejected request bodies by default. For streaming, gate each released segment or buffer the response according to approved policy. No downstream governance consumer reads unpersisted events directly from Event Hubs.

### 1.2 Claude Enterprise 1P governance evidence

```mermaid
sequenceDiagram
    autonumber
    participant C as Claude 1P Hosted Service
    participant A as Compliance API
    participant I as AI Platform 1P Ingestor
    participant U as Provider Usage Reporting
    participant H as Governance / Evidence Event Hubs
    participant W as Governance Persistence Service
    participant B as Immutable Blob Storage
    participant D as Downstream Governance Services
    C-->>A: Provider records eligible activity
    I->>A: Retrieve permitted records / checkpoint
    A-->>I: Available transcript + metadata
    I->>H: capture.evidence.requested (approved transcript bytes)
    H-->>I: Broker acknowledgment
    I->>I: Commit provider ingestion checkpoint
    opt Provider usage report available
        I->>U: Retrieve usage for report window
        U-->>I: Available provider usage metrics
        I->>H: usage.aggregate.recorded
        H-->>I: Broker acknowledgment
    end
    H-->>W: Consume transcript and available governance events
    W->>B: Persist complete event and transcript artifact
    B-->>W: Confirm evidence and event writes
    W->>H: compliance.transcript.ingested (Blob reference)
    H-->>W: Receipt accepted
    W->>W: Commit intake checkpoint
    H-->>W: Consume persistence receipt
    W->>B: Persist receipt event (no recursive receipt)
    B-->>W: Confirm receipt write
    W->>W: Commit receipt checkpoint
    D->>B: Read committed Claude 1P events / evidence
    B-->>D: Transcript, available metadata and usage
    D->>D: Retrospective governance and compliance processing
```

Claude 1P is a retrospective evidence source, not an inline gateway. Collect only eligible records and report partial capture explicitly. Authentication, authorization and usage events from provider sources are included only where actually available, never inferred from transcript content. API capabilities, retention, entitlement and record shape require verification.

## 2. Common event envelope

All normalized events follow CloudEvents structured JSON. Event type: `com.aiplatform.<component>.<action>.v1`. The `data` object is selected by event type. `specversion` is the CloudEvents standard version; event type suffix is the contract version.

| Field | Type | Requirement |
| --- | --- | --- |
| specversion | string | 1.0 |
| id | string | Stable event ID; unique with source |
| type | string | Exact registered event type |
| source | URI reference | Stable originating producer |
| subject | string | Resource or session when known |
| time | UTC timestamp | Occurrence time; ingestion completion for ingestion events |
| datacontenttype | string | application/json |
| dataschema | URI | Exact payload contract reference |
| correlationid | string | Required for request-bound contracts; workflow ID for ingestion |
| causationid | string | Parent event when known |
| traceparent | string | Verified W3C trace context when available |
| tenantid | string | Verified enterprise tenant when known |
| projectid | string | Onboarded project when attributed |
| environment | enum | dev, sit, uat, prod |
| region | string | Producing platform region; not provider data residency |
| category | enum | Functional grouping from registry |
| severity | enum | debug, info, warning, error, critical |
| classification | enum | public, internal, confidential, restricted |
| eventclass | enum | audit, security, usage, operational |
| data | object | Validated custom payload |

Common optional payload objects: `actor` (type, id, client_id); `outcome`; `duration_ms`; `error` (code, retryable); `evidence` (uri, content_hash, storage_state, size_bytes); `provenance` (native_event_id, table, resource_id, observed_at, collector). These fields are required where specified by an event contract. Never invent an unknown identity or correlation. Require verified actor attribution for authenticated request decisions where available, and record gaps for provider records.

## 3. Service-specific event contracts

Prefix the following names with `com.aiplatform.` and suffix `.v1`. The companion JSON Schema contains the exact types, enums, required fields and event-specific validation. Common optional payload fields are not repeated.

### Authentication and identity

| Event | Required data fields | Optional custom fields |
| --- | --- | --- |
| `gateway.token.validated` | target_audience, outcome | issuer, client_id, reason_code |
| `identity.token.exchange.completed` | auth_method, target_audience, outcome | client_id, reason_code |
| `identity.signin.completed` | outcome | sign_in_id, client_id, principal_id, conditional_access_status, reason_code |
| `identity.conditionalaccess.evaluated` | conditional_access_status, outcome | sign_in_id, policy_id, principal_id |
| `identity.group.membership.changed` | group_id, principal_id, action | change_id |
| `identity.access.review.completed` | outcome | group_id, principal_id, approval_id |

### Authorization and credentials

| Event | Required data fields | Optional custom fields |
| --- | --- | --- |
| `access.tool.authorized` | server_id, tool_name, operation, verdict, reason_code, catalogue_version | group_id, invocation_id |
| `access.tool.denied` | server_id, tool_name, operation, verdict, reason_code, catalogue_version | group_id, invocation_id |
| `access.server.token.validated` | target_audience, outcome | issuer, reason_code |
| `access.model.evaluated` | model_id, deployment_id, verdict, reason_code, policy_version | None |
| `credentials.retrieved` | server_id, auth_method, outcome | credential_ref, cache_hit, expiry_time |
| `credentials.failed` | server_id, auth_method, outcome, reason_code | credential_ref |
| `credentials.token.exchanged` | server_id, auth_method, outcome | expiry_time, target_audience |
| `keyvault.secret.accessed` | resource_id, action, outcome | secret_ref, principal_id, reason_code |

### Gateway boundary and usage

| Event | Required data fields | Optional custom fields |
| --- | --- | --- |
| `gateway.request.received` | http_method, route | api_id, client_id |
| `gateway.request.completed` | http_method, route, status_code, outcome | api_id, client_id, reason_code |
| `gateway.request.denied` | reason_code, status_code, outcome | route, client_id |
| `gateway.rate.limited` | limit, reason_code | retry_after_ms, route |
| `mcp.tool.invoked` | invocation_id, server_id, tool_name, operation | session_id, rpc_method, tool_hash, attempt |
| `mcp.tool.completed` | invocation_id, server_id, tool_name, outcome | response_code |
| `mcp.tool.failed` | invocation_id, server_id, tool_name, outcome, reason_code | response_code |
| `model.invoked` | model_id, deployment_id, provider, invocation_id | attempt |
| `model.completed` | model_id, deployment_id, invocation_id, outcome | None |
| `model.failed` | model_id, deployment_id, invocation_id, outcome, reason_code | None |
| `usage.tokens.recorded` | model_id, deployment_id, invocation_id, usage_source | input_tokens, output_tokens, total_tokens, cached_input_tokens, cost_amount, currency, pricing_version |
| `usage.aggregate.recorded` | source_system, window_start, window_end, metric_name, metric_value, unit, usage_source, aggregation_scope, report_id | model_id, currency |

### Policy and security enforcement

| Event | Required data fields | Optional custom fields |
| --- | --- | --- |
| `policy.evaluated` | policy_id, policy_version, direction, verdict, reason_code, outcome | server_id, tool_name, fail_mode, exception_id, invocation_id |
| `policy.timeout` | policy_id, direction, fail_mode, verdict, outcome | server_id, tool_name, exception_id |
| `dlp.inspected` | direction, scanner, verdict, finding_count | classification_labels, rule_id, server_id, tool_name |
| `dlp.violation.detected` | direction, scanner, verdict, finding_count, reason_code | classification_labels, rule_id |
| `safety.evaluated` | direction, scanner, verdict | finding_count, rule_id, risk_score |
| `killswitch.request.blocked` | scope, reason_code | server_id, tool_name, incident_id |
| `compliance.violation.detected` | rule_id, reason_code | resource_id, policy_id |
| `compliance.exception.applied` | exception_id, policy_id, verdict | reason_code |
| `network.connection.evaluated` | resource_id, verdict | network_rule_id, destination_host, destination_port, bytes_sent, bytes_received, reason_code |
| `waf.request.evaluated` | resource_id, verdict | rule_id, reason_code, route |

### Prompt, response and audit evidence

The Capture Service and Claude 1P ingestor publish evidence intake events; only the Governance Persistence Service emits confirmed persistence receipts.

| Event | Required data fields | Optional custom fields |
| --- | --- | --- |
| `capture.evidence.requested` | evidence_id, evidence_kind, capture_scope, content | Kind-specific fields required: model invocation/model/provider, MCP invocation/server, or transcript source/record/content_types |
| `capture.evidence.persistence.failed` | evidence_id, original_event_id, reason_code, retryable, outcome | None |
| `capture.prompt.persisted` | direction, invocation_id, model_id, provider, capture_scope, evidence_id, evidence, outcome | None |
| `capture.response.persisted` | direction, invocation_id, model_id, provider, capture_scope, evidence_id, evidence, outcome | None |
| `capture.inbound.persisted` | direction, evidence_id, evidence, outcome | server_id, tool_name, invocation_id |
| `capture.outbound.persisted` | direction, evidence_id, evidence, outcome | server_id, tool_name, invocation_id |
| `capture.failed` | direction, outcome, reason_code | invocation_id, server_id |
| `capture.outbox.persisted` | direction, evidence, outcome | invocation_id, original_event_id (legacy; not used in the proposed Event Hubs-only path) |
| `capture.replayed` | original_event_id, original_source, outcome | retry_count |
| `compliance.transcript.ingested` | source_system, record_id, outcome, evidence_id, evidence, capture_scope, content_types | source_time_start, source_time_end, message_count |

### Governance administration

| Event | Required data fields | Optional custom fields |
| --- | --- | --- |
| `killswitch.changed` | scope, enabled, outcome | server_id, incident_id, change_id, reason_code |
| `project.changed` | project_id, action, outcome | owner_id, change_id |
| `catalogue.changed` | catalogue_version, action, outcome | server_id, tool_name, change_id |
| `registry.model.changed` | model_id, action, outcome | registry_id, change_id |
| `configuration.changed` | configuration_id, configuration_version, action, outcome | change_id |
| `admin.action.completed` | action, resource_id, outcome | change_id, reason_code |

### Governance infrastructure health

| Event | Required data fields | Optional custom fields |
| --- | --- | --- |
| `audit.reconciled` | expected_count, actual_count, window_start, window_end, outcome | hub_name |
| `audit.gap.detected` | expected_count, actual_count, window_start, window_end | hub_name, incident_id |
| `event.validation.failed` | original_event_id, original_source, validation_code | reason_code |
| `eventhub.publish.failed` | hub_name, reason_code | retry_count |
| `eventhub.consumer.lag.detected` | hub_name, consumer_group, lag_count | None |
| `eventhub.throttled` | hub_name | reason_code |

## 4. Claude 1P captured event example

Synthetic Claude 1P example, not an actual Compliance API response. Two events describe one evidence artifact: the intake message carries the approved content; the persistence receipt carries only the Blob reference. Both complete event envelopes are persisted in Blob Storage, in addition to the extracted transcript artifact. Downstream consumers use committed Blob records and authorized artifact references. The sample uses base64 to preserve exact bytes, **not as encryption**. Actual payload access must be restricted.

### 4.1 Evidence intake event (Claude 1P ingestor → Event Hubs)

```json
{
  "specversion": "1.0",
  "id": "a6942be5-1371-54b0-8df7-f6f8350a7001",
  "type": "com.aiplatform.capture.evidence.requested.v1",
  "source": "/aiplatform/prod/eastus/claude-1p-ingestor",
  "subject": "claude/session/session-example-001",
  "time": "2026-12-14T05:35:10Z",
  "datacontenttype": "application/json",
  "dataschema": "https://schemas.example.com/aiplatform/governance-events/v1.json#/$defs/capture.evidence.requested",
  "correlationid": "ingestion-example-001",
  "environment": "prod",
  "region": "eastus",
  "category": "capture",
  "severity": "info",
  "classification": "restricted",
  "eventclass": "audit",
  "data": {
    "source_system": "claude-enterprise-1p",
    "record_id": "session-example-001",
    "evidence_id": "evidence-example-001",
    "capture_scope": "partial",
    "content_types": [
      "prompt",
      "response"
    ],
    "message_count": 2,
    "provenance": {
      "native_event_id": "session-example-001",
      "observed_at": "2026-12-14T05:35:12Z",
      "collector": "claude-1p-ingestor"
    },
    "evidence_kind": "transcript",
    "content": {
      "media_type": "application/json",
      "encoding": "base64",
      "body_base64": "eyJtZXNzYWdlcyI6W3sicm9sZSI6InVzZXIiLCJjb250ZW50IjoiU3VtbWFyaXplIHRoZSBhcHByb3ZlZCBwb2xpY3kuIn0seyJyb2xlIjoiYXNzaXN0YW50IiwiY29udGVudCI6IlVzZSBhcHByb3ZlZCBBSSBzZXJ2aWNlcyBvbmx5LiJ9XX0=",
      "content_hash": "sha256:9cf5364e3c11937c91eced8443f6b548403128464bb869f35b73dd32c4d95330",
      "size_bytes": 137
    }
  }
}
```

### 4.2 Evidence persisted event (Governance Persistence Service → Event Hubs → Blob)

```json
{
  "specversion": "1.0",
  "id": "e6942be5-1371-54b0-8df7-f6f8350a7001",
  "type": "com.aiplatform.compliance.transcript.ingested.v1",
  "source": "/aiplatform/prod/eastus/evidence-persistence-service",
  "subject": "claude/session/session-example-001",
  "time": "2026-12-14T05:35:12Z",
  "datacontenttype": "application/json",
  "dataschema": "https://schemas.example.com/aiplatform/governance-events/v1.json#/$defs/compliance.transcript.ingested",
  "correlationid": "ingestion-example-001",
  "environment": "prod",
  "region": "eastus",
  "category": "platform",
  "severity": "info",
  "classification": "restricted",
  "eventclass": "audit",
  "data": {
    "source_system": "claude-enterprise-1p",
    "record_id": "session-example-001",
    "evidence_id": "evidence-example-001",
    "outcome": "success",
    "evidence": {
      "uri": "https://evidence.example.com/claude/session-example-001.json",
      "content_hash": "sha256:9cf5364e3c11937c91eced8443f6b548403128464bb869f35b73dd32c4d95330",
      "storage_state": "immutable",
      "size_bytes": 137
    },
    "provenance": {
      "native_event_id": "session-example-001",
      "observed_at": "2026-12-14T05:35:12Z",
      "collector": "claude-1p-ingestor"
    },
    "capture_scope": "partial",
    "content_types": [
      "prompt",
      "response"
    ],
    "message_count": 2
  },
  "causationid": "a6942be5-1371-54b0-8df7-f6f8350a7001"
}
```

For live model calls, `capture.prompt.persisted` and `capture.response.persisted` reference separate evidence artifacts linked by the same invocation ID. For hosted Claude 1P, use the transcript event above. If a provider only exposes aggregate usage, use `usage.aggregate.recorded` with a report window, metric name, unit, attribution scope and report ID. Use `usage.tokens.recorded` for attributable model invocation usage; do not treat aggregate and invocation totals as additive without reconciliation.

## 5. Event Hubs → Blob Storage → downstream processing

**Architecture decision:** Event Hubs receives all governance events. The Governance Persistence Service is the sole writer of normalized events and evidence to the central governance Blob dataset. Downstream services read committed records from Blob, not the ingestion hubs. The former Evidence Persistence Service is expanded to cover every governance event domain; the existing service identifier may be retained for compatibility.

| Ingestion stream | Data persisted to Blob | Logical storage domain |
| --- | --- | --- |
| security-events | Authentication successes/failures, authorization allow/deny, identity and credential access | authentication, authorization, security |
| governance-events | Gateway metadata, policies, DLP, safety, administrative actions | governance |
| ai-usage-events | Model usage, tokens, costs and aggregate reports | usage |
| evidence-ingress | Full approved evidence intake envelope and request/response bytes | evidence (restricted) |
| captured-exchanges | Evidence persistence receipts and references | evidence-receipts |
| infrastructure-events | Explicit governance event delivery failures, audit gaps and persistence pipeline health | operational |
| quarantine-events | Invalid records, isolated from committed dataset | quarantine (restricted) |

```mermaid
flowchart TD
    A[APIM / Entra ID] -->|Authentication| H[Azure Event Hubs]
    P[Access / Policy / Credentials] -->|Authorization and policy| H
    C[Capture Service] -->|Request / response payload evidence| H
    U[Model Gateway / Usage Collectors] -->|Usage metrics| H
    I[Claude 1P Ingestor] -->|Compliance evidence and usage| H
    Z[Native Identity / Security Event Adapters] -->|Governance events only| H
    H --> W[Governance Persistence Service]
    W --> V[Schema validation / deduplication / routing]
    V --> B[(Central Governance Blob Storage)]
    V --> Q[(Restricted Quarantine)]
    W -->|Evidence receipts only| H
    subgraph Storage[Logical Blob domains]
        BA[Authentication and Authorization]
        BP[Prompt / Response Payloads and Evidence]
        BU[Usage Metrics]
        BG[Policy / Security / Operational Events]
    end
    B --> BA & BP & BU & BG
    BA & BP & BU & BG --> D[Committed Blob Data Access]
    D --> CO[Compliance and Audit Service]
    D --> SE[Security Analytics / Sentinel Adapter]
    D --> US[Usage and Cost Analytics]
    D --> EV[Evidence Review / DLP Analysis]
    D --> UI[Governance Dashboard / Reporting]
```

The diagram shows logical event streams and storage domains, not a requirement to use one shared container or physical hub. Separate restricted evidence from metadata using independent containers and RBAC. Only explicit governance events enter this pipeline. Native event adapters map supported identity and security facts into the common envelope; they do not collect or forward generic service logs.

### 5.1 Governance Persistence Service

1. Consume each normalized Event Hub using a dedicated consumer group and managed identity. Validate the registered event schema and producer provenance; classify and route records into the correct Blob domain.
2. Persist the complete CloudEvents envelope and `data` for every valid event, including denied and failed authentication/authorization. For evidence intake, verify decoded byte length and SHA-256, persist approved content separately, and retain the complete intake envelope in restricted storage. No raw credentials or unapproved content may be stored.
3. Use deterministic keys derived from `source` + `id` for events, and scoped evidence IDs for content. Conditionally create blobs, verify existing data on replay, and never overwrite immutable records. If an event includes evidence, write the artifact first, then the event and commit marker referencing all required objects. No marker is visible to downstream processors until the record is complete.
4. For evidence intake, publish the existing evidence persistence receipt to Event Hubs after required writes. Persist that receipt as an ordinary event; never generate a receipt for a receipt. Authentication, authorization and other events do not need a new receipt contract: their committed Blob event/marker is the persistence record.
5. Checkpoint only after required durable writes, commit marker and any required receipt publication. Retry transient failures; securely quarantine non-retryable records with an incident and explicit disposition. Do not silently discard or advance past unhandled records.
6. Monitor persistence lag, retention headroom, failed writes and duplicate conflicts. Reconcile accepted distinct event IDs with committed Blob records, evidence artifacts and expected coverage. Stop governed traffic at the approved backlog safety threshold.

### 5.2 Blob logical layout (proposed)

Separate containers or accounts according to classification and access requirements. Illustrative paths within each domain container:

```text
authentication/<env>/<region>/<yyyy>/<mm>/<dd>/<event-key>.json
authorization/<env>/<region>/<yyyy>/<mm>/<dd>/<event-key>.json
security/<env>/<region>/<yyyy>/<mm>/<dd>/<event-key>.json
governance/<env>/<region>/<yyyy>/<mm>/<dd>/<event-key>.json
usage/<env>/<region>/<yyyy>/<mm>/<dd>/<event-key>.json
operational/<env>/<region>/<yyyy>/<mm>/<dd>/<event-key>.json
evidence-events/<env>/<region>/<yyyy>/<mm>/<dd>/<event-key>.json
evidence-artifacts/<env>/<region>/<tenant-scope>/<evidence-key>.<ext>
evidence-receipts/<env>/<region>/<yyyy>/<mm>/<dd>/<event-key>.json
commits-<domain>/<env>/<region>/<yyyy>/<mm>/<dd>/<event-key>.json
```

`event-key` is a deterministic hash of the source and event ID using an unambiguous encoding; `evidence-key` is similarly scoped to avoid collisions. The date is the stable occurrence date, not the retry date. Commit markers contain event ID/source, event Blob reference, required artifact references and hashes, and persistence timestamp. Keep evidence marker containers restricted; general analytics receives only permitted metadata. Commit markers are storage metadata, not new CloudEvents types. Preserve original CloudEvent occurrence time, native provenance and schema version. Apply approved WORM retention and legal hold to the audit domains. Small-file batching/compaction into derived analytical storage is optional and must not replace original audit records or their identity.

### 5.3 Downstream data consumption sequence

```mermaid
sequenceDiagram
    autonumber
    participant H as Event Hubs
    participant W as Governance Persistence Service
    participant B as Governance Blob Storage
    participant D as Downstream Consumer
    participant S as Consumer State / Derived Store
    H->>W: Deliver governance event + payload if applicable
    W->>W: Validate schema and deduplicate
    opt Event contains evidence
        W->>B: Write approved evidence artifact
        B-->>W: Artifact persisted
    end
    W->>B: Write full CloudEvent envelope
    B-->>W: Event persisted
    W->>B: Publish immutable commit marker
    B-->>W: Committed record available
    opt Evidence receipt required
        W->>H: Publish stable evidence persistence receipt
        H-->>W: Receipt accepted
    end
    W->>W: Commit Event Hubs checkpoint
    loop Each downstream consumer independently
        D->>B: Discover unread committed records in permitted domains
        B-->>D: Commit markers / Blob references
        D->>B: Read event and authorized evidence if needed
        B-->>D: Persisted data
        D->>D: Process idempotently using source + event ID
        D->>S: Save results and consumer progress
    end
```

Proposed discovery mechanism: scheduled listing of commit markers with overlapping lookback and durable processed-ID tracking to handle late records and retries. Consumers can be backfilled from Blob independently of Event Hubs retention. An optional notification may carry only a committed Blob pointer via Event Hubs; consumers must still read the authoritative payload from Blob. No notification is required for the baseline. Consumer progress and derived results live in separate writable stores, not in the immutable audit dataset.

| Downstream consumer | Blob input | Output |
| --- | --- | --- |
| Compliance / Audit | Authentication, authorization, policy decisions, evidence and receipts | Audit trail and control assessment |
| Security Analytics | Auth failures, access denials, policy and security facts | Security findings / Sentinel adapter |
| Usage / FinOps | Model usage and approved provider aggregates | Consumption and cost reporting |
| Evidence Review | Authorized prompt / response payloads, Claude transcripts, hashes | Review findings and investigation evidence |
| Governance Dashboard | Permitted metadata and derived metrics | Enterprise governance visibility |
| Reconciliation Service | Committed events, evidence hashes, receipts and producer control totals | Missing / duplicate event and evidence gap reports |

Downstream analysis is asynchronous and does not replace inline authentication, authorization, DLP or kill-switch enforcement. Downstream services that generate new governance findings publish those as new CloudEvents through Event Hubs, not directly into the authoritative dataset.

## 6. Evidence and security rules

- Transport permitted prompt/response bytes through the restricted evidence hub, separately from other governance event streams; encrypt in transit and at rest, restrict access, and apply approved retention/immutability and legal hold to Blob. Do not send raw evidence to service logs, Sentinel or general event streams. Do not include SAS URLs, bearer tokens, API keys or credentials in any event.
- Hash the exact persisted evidence bytes using SHA-256. Use stable artifact identifiers and an authorized retrieval path. Record full/redacted/partial coverage, and never represent redacted or partial evidence as a complete original.
- For inline governance, obtain Event Hubs acknowledgment of mandatory inbound evidence and allow/deny decisions before execution; inspect outbound evidence and obtain acknowledgment before release. Fail closed if mandatory publishing or policy is unavailable. For retrospective ingestion, advance the provider checkpoint only after broker acknowledgment; the persistence consumer maintains a separate checkpoint after all Blob writes, commit marker and required receipt publication. Downstream consumers advance only after processing committed Blob records.
- Use source IDs and timestamps where available; keep ingestion timestamps distinct. Do not infer provider identity or per-message usage. Protect event metadata as sensitive data.
- Measure total requests and success/denial/error rates from gateway completion facts; token/cost measures from usage facts. Deduplicate and account for retries and provider reporting granularity.

## 7. Decisions and acceptance

| Decision | Required resolution |
| --- | --- |
| Audit ACK | Proposed Event Hubs ACK before execution/release, with asynchronous Blob persistence. Risk/Compliance must approve replacing the prior WORM-before-execution or outbox boundary. |
| Kill switch | Align enforcement location with capture-first requirement. |
| Evidence transport | Approve restricted content transport, size/chunk contract, retention headroom, retry/quarantine and persistence lag thresholds. Bound each event to the configured broker limit including serialization overhead; oversized evidence requires a verified chunk/manifest contract, not direct producer-to-Blob writes. |
| Blob-first consumption | Confirm domain/container isolation, commit marker format, discovery cadence, access control, replay window and downstream freshness SLOs. |
| Evidence retention | Compliance approval of data capture, redaction, retention and legal holds. |
| Claude 1P | Verify actual provider contract, coverage, identity and usage granularity against a permitted sample. |
| Schema registry | Replace illustrative schema host and approve scoped contracts before deployment. |

Acceptance: validate event contracts and real source mappings; test allow/deny/failure paths, capture-before-execution, stream release, duplicate delivery, outage and replay, missing evidence, usage reconciliation, and regional failover. Verify every accepted normalized event is committed to Blob, authentication and authorization denials are retained, partial evidence is never exposed as complete, receipt processing cannot loop, and downstream consumers cannot read ingestion hubs or uncommitted evidence. Test Blob-only replay and late arrival discovery. This draft validates both synthetic Claude events, not live integrations. The companion schema contains 58 event contracts; generic service-log, pod-state and log-export failure contracts have been removed. Explicit governance pipeline health events remain. Commit markers are separate storage metadata. The evidence chunking contract and live integration tests are outstanding.

## References

Revised from `AI_Platform_Events_Design.md` and `ai-platform-events-v1.json`. Project design inputs: `arch_diag.jpeg`, `MCP Gateway Core Flow Diagram.png`, `01-foundations.md` (ADR-008/009), `02-infrastructure-terraform.md` (30-shared), `03-cluster-platform.md` (Step 10), `06-gateway-and-mcp-onboarding.md` (Steps 15–16), `08-release-to-production.md` (Step 18). Companion files: `ai-platform-governance-events-v1.json`, `claude-1p-governance-event-example.json`, `claude-1p-evidence-request-example.json`. Scope and new payloads are proposed design changes, not deployed capabilities.
