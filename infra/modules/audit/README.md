# Module: audit

The audit pipeline (plan D7): an Event Hubs namespace with its hubs, and the evidence storage account with `outbox` and `evidence` containers.

## What it guarantees

- Event Hubs: no SAS keys, TLS 1.2, admits only listed subnets and IPs (none means public access off), system-assigned identity.
- Readers (`event_hubs_reader_principal_ids`) get Azure Event Hubs Data Receiver on the namespace: they can read every hub, not send or manage. None by default.
- Capture (on by default) copies every event into `evidence`, written with the namespace's own identity.
- Storage: no account keys, no anonymous access, no IP allowed; only trusted Azure services and listed subnets pass.
- Time-based immutability on `evidence` (365 days, locked, by default).
- Basic Event Hubs is rejected: it has no Capture.

Used by: `env/data`.

## Inputs and outputs

See `variables.tf` and `outputs.tf`; every variable has a description and, where a wrong value is possible, a validation.

## Test

```bash
# from infra/
scripts/check.sh test modules/audit
```

Tests use a mocked provider: no Azure sign-in, nothing is created.
