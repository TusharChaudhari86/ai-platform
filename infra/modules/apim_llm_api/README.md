# Module: apim_llm_api

The LLM API on APIM (plan D1): Entra token in, Azure OpenAI called with APIM's own identity.

## What it guarantees

- Policy order: kill switch, token, permission (`llm.invoke` or `LLM.Invoke.All`), block list, per-caller token limit, managed identity to the backend, audit.
- Audit records go to an event hub through a managed-identity logger; no connection string.
- HTTPS only, no subscription keys.

Used by: `env/gateway`.

## Inputs and outputs

See `variables.tf` and `outputs.tf`; every variable has a description and, where a wrong value is possible, a validation.

## Test

```bash
# from infra/
scripts/check.sh test modules/apim_llm_api
```

Tests use a mocked provider: no Azure sign-in, nothing is created.
