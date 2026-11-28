# core stack

Environment services in one region (plan §9.2), applied by `environments/<env>/core` once per region.

- Key Vault (`modules/key_vault`), audit stream and evidence (`modules/audit`), model account (`modules/model_backend`), all with private endpoints in the zone's landing spoke, found by name.
- The APIM managed identity (`apim_principal_id`) is the only principal granted model access and send rights on `llm-audit`.
- Infrastructure metric alerts (Event Hubs throttling, server errors, Capture backlog, Key Vault availability) to an action group. Gateway-level alerts are added when the gateway emits its telemetry.

Workload identities and their access to these resources come from the `cluster` stack, which is applied after this one.
