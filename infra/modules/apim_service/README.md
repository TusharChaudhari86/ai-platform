# Module: apim_service

An API Management instance placed in a subnet, with its public IP.

## What it guarantees

- System-assigned managed identity (calls Azure OpenAI and Event Hubs).
- User-assigned identity `token_exchange_identity_name`, attached to APIM, to sign token exchanges for mcp-gateway. Entra accepts only user-assigned identities as federated credentials.
- Management API versions older than 2021-08-01 rejected; no TLS 1.0/1.1, SSL 3.0 or 3DES.
- Developer portal sign-up off.
- Defaults are production-grade (Premium, Internal); only Developer and Premium are accepted, because other tiers cannot join a VNet this way.

Used by: `env/apim`.

## Inputs and outputs

See `variables.tf` and `outputs.tf`; every variable has a description and, where a wrong value is possible, a validation.

## Test

```bash
# from infra/
scripts/check.sh test modules/apim_service
```

Tests use a mocked provider: no Azure sign-in, nothing is created.
