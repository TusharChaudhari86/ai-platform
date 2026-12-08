# Module: apim_llm_api

The LLM API on APIM (plan D1): Entra token in, Azure OpenAI called with APIM's own identity.

## What it guarantees

- Policy order: kill switch, token, permission (`llm.invoke`, or any `LLM.Invoke.<model>` role), block list, the requested model (users: an access group that grants it; apps: the role `LLM.Invoke.<model>`, plan D25), per-caller token limit, managed identity to the backend, audit.
- Every exit (each refusal, the end of `outbound`, `on-error`) includes the edge-event fragment of the `apim_logging` module: one event per request with authentication, authorization and token usage (logging plan L4).
- HTTPS only, no subscription keys.
- Only stateless inference routes are published, all `POST`: `/v1/chat/completions`, `/v1/embeddings` and the same two under `/deployments/{deployment-id}/`. APIM calls the backend with one identity shared by every caller, so stateful routes (files, batches, assistants, threads, vector stores, responses) are not exposed, and `store` is forced to `false` on chat completions.

Used by: `env/gateway`.

## Inputs and outputs

See `variables.tf` and `outputs.tf`; every variable has a description and, where a wrong value is possible, a validation.

## Test

```bash
# from infra/
scripts/check.sh test modules/apim_llm_api
```

Tests use a mocked provider: no Azure sign-in, nothing is created.
