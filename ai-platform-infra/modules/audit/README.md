# audit

Audit stream and evidence store for one environment and region (plan §9.2, D7, D11).

- **Event Hubs Premium** namespace, Entra-only, no public access, private endpoint. Hubs `mcp-exchanges`, `llm-audit`, `first-party`, each with consumer groups for usage and cost, security, and future subscribers.
- **Capture** writes every hub to the `evidence` container as Avro, using a user-assigned identity that holds only Storage Blob Data Contributor on that container.
- **Storage**: geo-zone-redundant, shared key off. Containers `outbox` (gateway fallback, expires after `outbox_delete_after_days`) and `evidence` (time-based retention; cool then archive tier).
- **Retention lock**: `evidence.locked = true` only in production after G4, because a locked policy cannot be shortened or removed.
- **Legal hold** is set and cleared by Compliance through a custom role that bootstrap assigns; Terraform never sets holds.

## Storage network mode (gate G4)

Capture writes over the storage public endpoint as a trusted Azure service. `trusted_instance` (default) leaves that endpoint on but denies everything except this Event Hubs namespace through a resource instance rule, and tags the account `public-access-exception = G4-event-hubs-capture` so the plan check allows it. If G4 shows Capture works with the endpoint off, switch to `private_only`. If Capture cannot write into an immutable container at all, G4's fallback is a plain staging container plus an evidence writer.

The gateway's and ingestor's send and write rights are granted by the cluster stack; the APIM identity's send right on `llm-audit` is granted here through `llm_audit_senders`.
