# AI Platform | Centralized Logging Plan

## 1. Objective and architecture

Build a low-cost, non-production proof of concept (PoC) Azure native logging pipeline for APIM authentication, AKS MCP Gateway container logs and Capture Service request/response evidence. All normal ingestion must pass through Azure Event Hubs before reaching final storage. Use AKS, not ARO, for this implementation. Use synthetic or approved non-sensitive test data only. All three producers share one Basic Event Hubs namespace and one Event Hub; routing is by CloudEvents `type`.

```mermaid
flowchart TD
    A[APIM JWT policies + envelope fragment] --> E[Single Event Hub: ai-platform-logs]
    B[AKS container stdout / stderr] --> F[Fluent Bit DaemonSet]
    F --> P[Log Publisher + envelope builder]
    P --> E
    C[Capture Service + shared logging SDK] --> E
    E --> L[Single Azure Function consumer: route by event type]
    L --> W[Log Analytics custom tables]
    L --> S[Blob capture evidence]
    W --> D[Azure Monitor Workbooks]
```

## 2. Infrastructure to provision

Use Terraform for Azure resources, Helm/GitOps for AKS workloads and version-controlled APIM policies. Reuse existing platform resources where appropriate. Provision only one PoC environment and region; do not provision production or DR infrastructure.

| Component | Configuration |
|---|---|
| Event Hubs | One Basic namespace (1 throughput unit), one hub `ai-platform-logs`, 2 partitions, 1 day retention, existing `$Default` consumer group only. Use AMQP via Azure SDK/native APIM logger. No Premium, Kafka, Event Hubs Capture, or Event Hubs private endpoint. |
| APIM | Managed identity, reusable policy fragment, Event Hub logger. |
| AKS | OIDC issuer and Workload Identity, Fluent Bit DaemonSet, internal Log Publisher Deployment/Service. |
| Azure Functions | One Event Hub triggered Function with routing by event type; `$Default` consumer group; managed identity; reuse approved checkpoint storage or provision a container for checkpoints. Use a consumption hosting option compatible with the required connectivity. |
| Log Analytics | Workspace, three custom tables, Data Collection Rules (DCRs), private ingestion endpoint/AMPLS as required. |
| Blob Storage | Non-public containers for capture evidence, mutable outbox, chunk staging and restricted quarantine. Enable approved test retention; production WORM locking is out of scope for the PoC. |
| Azure Monitor | Three Workbooks, alerts and ingestion health monitoring. |

## 3. Log producer configuration

| Producer | Collection and publishing |
|---|---|
| APIM | Validate Entra JWT. Generate/overwrite trusted correlation ID before validation. Record success in inbound and authentication failures in `on-error`; capture authorization denials where enforced. Build CloudEvents JSON using a common `include-fragment` policy and C# expressions; publish via `log-to-eventhub` using a managed identity logger. Never log tokens or raw Authorization headers. |
| AKS MCP Gateway | Applications emit structured JSON to stdout/stderr. Fluent Bit tails `/var/log/containers/*.log`, parses CRI/multiline logs, filters approved namespaces, enriches with cluster/pod/container metadata, persists offsets and buffers to disk. Forward JSON batches over authenticated internal HTTPS to Log Publisher. Publisher normalizes/validates events, builds the envelope and sends via Azure Event Hubs SDK using AKS Workload Identity. Return success only after Event Hubs accepts the batch (or a durable quarantine write); retry otherwise. |
| Capture Service | Shared logging SDK builds envelopes for request and response as separate linked events, including denied requests and terminal failures. Persist request evidence before executing tools. Publish using Event Hubs SDK and Workload Identity; preserve event IDs on retry. Use durable Blob outbox on failure and replay to Event Hubs; fail closed if neither is available. Persist response evidence before delivery where possible; handle streaming explicitly. |

APIM authentication here means gateway JWT validation, not Entra sign-in logs. If actual sign-in/audit logs are required, onboard them separately through Entra diagnostic settings and normalize them. Native APIM logging is not a durable acknowledgement gate; if lossless authentication auditing is mandatory, validate an acknowledged publishing path before production.

## 4. Enterprise event envelope

Use CNCF CloudEvents 1.0 structured JSON (`application/cloudevents+json`), W3C Trace Context, OpenTelemetry severity conventions and JSON Schema. All producers implement the same contract; APIM uses a policy fragment, AKS uses Log Publisher, Capture uses the shared SDK. Do not wrap an existing valid envelope twice.

```json
{
  "specversion": "1.0",
  "id": "550e8400-e29b-41d4-a716-446655440000",
  "source": "/ai-platform/prod/eastus/mcp-gateway",
  "type": "com.aiplatform.mcp.tool.invoked.v1",
  "time": "2026-12-08T10:30:00Z",
  "subject": "jira/search_issues",
  "datacontenttype": "application/json",
  "dataschema": "https://schemas.example.com/mcp/tool-invoked/v1.json",
  "traceparent": "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01",
  "correlationid": "req-10001",
  "projectid": "mizassist",
  "environment": "prod",
  "region": "eastus",
  "classification": "confidential",
  "severity": "INFO",
  "tenantid": "11111111-1111-4111-8111-111111111111",
  "data": {
    "server": "jira",
    "tool": "search_issues",
    "user_id": "user-101",
    "operation": "read",
    "outcome": "success",
    "duration_ms": 125,
    "policy_verdict": "allowed",
    "http_status": 200
  }
}
```

| Attributes | Meaning / constraints |
|---|---|
| `specversion`, `id`, `source`, `type` | CloudEvents required attributes. Source + ID uniquely identify an event; type includes event name and payload version. |
| `time`, `subject`, `datacontenttype`, `dataschema` | Event occurrence time in UTC, resource involved, payload media type, versioned schema URI. Required by platform contract. |
| `traceparent`, `correlationid` | W3C trace context and trusted request identifier, propagated across services. Never invent missing traces. |
| `projectid`, `tenantid` | Trusted onboarded project and Entra tenant identifiers, derived from verified identity/configuration. |
| `environment`, `region` | Deployment context from trusted configuration. |
| `classification`, `severity` | Approved sensitivity taxonomy and severity (TRACE, DEBUG, INFO, WARN, ERROR, FATAL). |
| `data` | Custom event payload validated against the schema selected by `type`/`dataschema`. |

Require `environment`, `region`, `classification`, `severity` and `data` for all events. Request-specific extensions are mandatory when applicable; omit unavailable values for startup logs or unverified authentication failures, never fabricate them. Use a stable event ID across retransmissions; for generic container logs derive a stable ID from container identity and original log record identity where needed. The schema URL and IDs above are examples, not deployed values. Maintain envelope and payload schemas in a central Git repository, enforce compatibility in CI and register actual schema URIs. Breaking payload changes require a new major event type version.

## 5. Custom payloads and storage routing

| Stream / event type (`com.aiplatform.` prefix) | Custom `data` fields | Destination |
|---|---|---|
| `auth.validation.v1` | user_id (verified Entra oid), application_id, authentication_method, outcome, failure_reason, http_status, source_ip if approved | `AuthenticationLogs_CL` |
| `mcp.tool.invoked.v1` / `mcp.container.log.v1` | server, tool, user_id, operation, outcome, policy_verdict, duration_ms, http_status; generic logs use message, severity context and Kubernetes metadata | `MCPGatewayLogs_CL` |
| `capture.request.v1` / `capture.response.v1` | exchange_id, user_id, direction, content_type, payload, payload_hash (SHA-256), payload_size_bytes, capture_status | Full permitted envelope in Blob; metadata only in `CaptureMetadata_CL` |

The single consumer validates schemas, checks allowed source/type combinations, routes by CloudEvents `type`, transform to DCR streams and ingest using Azure Monitor Logs Ingestion API. Map event time to `TimeGenerated`; retain EventId, Source, EventType, CorrelationId, TraceId, ProjectId, Environment, Region, Classification, Severity and approved payload fields. Capture metadata includes evidence ID/blob key (no SAS URL), hash, size and status; never raw input/output. Write evidence before marking capture complete in metadata. Blob key: `environment/region/project/YYYY/MM/DD/exchange_id/event_id.json`. Use approved PoC retention; configure WORM retention and legal hold before production as required.

Use stable IDs for replay, conditional Blob creates and KQL deduplication by Source + EventId (Log Analytics is append-only; retries can create duplicates). Checkpoint after successful processing or durable handoff to retry/quarantine. Configure bounded retries and replay tooling; Event Hubs has no native dead-letter queue. Ensure retry exhaustion cannot silently lose events. Event Hubs Capture is unavailable in Basic; the Function writes the canonical Blob evidence.

## 6. Security and reliability

* Use Entra identities and scoped RBAC: Event Hubs Data Sender/Receiver, Monitoring Metrics Publisher on DCRs and Storage Blob Data Contributor on required containers. Use encryption in transit and at rest and disable local/SAS authentication where supported. Basic Event Hubs does not support Private Link or IP firewall rules; use its public service endpoint with Entra authentication and approved outbound access. Do not weaken existing production network policies. If public endpoints are prohibited even for synthetic PoC data, stop and obtain approval or use Standard as the minimum alternative. Validate APIM identity-based logger connectivity. Restrict receiver access to the single Function because all event types share the same hub.
* Classify and redact before publishing; exclude secrets, credentials and prohibited personal/payment data. Restrict capture evidence/quarantine access. Do not sample audit events. Apply retention approved by Compliance.
* Respect APIM logger 200 KB and Event Hubs Basic 256 KB publication limits, including overhead. Proposed large-capture strategy: versioned chunk events (serialized size at most 128 KiB, including JSON/base64 and envelope), shared exchange/payload IDs, chunk index/count and hashes; consumer durably stages, verifies and reassembles before canonical Blob write. Use the SDK batch size check to account for AMQP overhead. Never silently truncate evidence. Blob outbox/staging are reliability exceptions, not bypasses of Event Hubs ingestion.
* Alert on publish failures, buffer exhaustion, consumer lag (alert well before the 24-hour retention expires), schema rejects, missing evidence, incomplete chunks and reconciliation gaps. Reconcile unique expected event IDs across producers, hubs and sinks (not raw counts, because one request generates multiple events).

## 7. Build order and acceptance criteria

1. Freeze schemas, event types, data classification and retention policy with platform/security owners.
2. Provision Event Hubs, identities, networking, Blob, Log Analytics, DCRs and checkpoint storage using Terraform.
3. Configure APIM policies, deploy Fluent Bit and Log Publisher, and integrate Capture SDK.
4. Deploy the single consumer, routing, retry/quarantine, chunk reassembly and replay logic. Do not create separate consumer groups or competing independent consumer applications.
5. Create Workbooks: authentication success/failure/denials; MCP usage/errors/latency/policy verdicts; capture completeness/evidence status. Enable project, environment and correlation ID filters.
6. Verify success/failure/denied requests, cross-service correlation, schema compatibility, no secret leakage, oversized and streaming payloads, duplicate replay, Event Hubs outage/outbox, sink outage and recovery. Verify that all three event types traverse the same hub and reach their intended sinks, and that the consumer catches up before the 24-hour retention expires. Require no unexplained audit gaps in failure tests before production.

## 8. Decisions to confirm before production

PoC defaults: Basic SKU, one throughput unit, two partitions, one Event Hub, one consumer group and 24-hour retention. Confirm PoC public endpoint approval before deployment. Basic is not the production banking baseline: shared-stream access, short retention, no Private Link, no native Capture and limited publication size are accepted only for synthetic/approved non-sensitive PoC data. Before production, reassess tier, private connectivity, event stream isolation, log volume, partition sizing, approved retention/WORM lock, namespace allowlist, source IP collection, APIM durable audit requirement and streaming capture semantics. Existing direct Log Analytics diagnostics may need separate treatment for platform health or governance mandates; do not use them to bypass this application log pipeline.

## References

* [CloudEvents specification](https://github.com/cloudevents/spec/blob/v1.0.2/cloudevents/spec.md) | [W3C Trace Context](https://www.w3.org/TR/trace-context/) | [OpenTelemetry logs data model](https://opentelemetry.io/docs/specs/otel/logs/data-model/)
* [APIM Event Hub logging](https://learn.microsoft.com/en-us/azure/api-management/api-management-howto-log-event-hubs) | [APIM log policy limits](https://learn.microsoft.com/en-us/azure/api-management/log-to-eventhub-policy)
* [Fluent Bit Kubernetes](https://docs.fluentbit.io/manual/installation/downloads/kubernetes) | [Event Hubs limits](https://learn.microsoft.com/en-us/azure/event-hubs/event-hubs-quotas)
* [Reliable Functions event processing](https://learn.microsoft.com/en-us/azure/azure-functions/functions-reliable-event-processing) | [Logs Ingestion API](https://learn.microsoft.com/en-us/azure/azure-monitor/logs/logs-ingestion-api-overview)

* [Event Hubs tier comparison](https://learn.microsoft.com/en-us/azure/event-hubs/compare-tiers)
