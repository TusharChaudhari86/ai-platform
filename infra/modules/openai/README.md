# Module: openai

An Azure OpenAI account and its model deployments.

## What it guarantees

- No API keys; no outbound calls of its own.
- Firewall denies everything except listed IPs and subnets; with neither, public access is off.
- Deployments stay on their version until Azure retires it; provisioned SKUs are rejected.
- `Cognitive Services OpenAI User` for the listed principals.

Used by: `env/data`.

## Inputs and outputs

See `variables.tf` and `outputs.tf`; every variable has a description and, where a wrong value is possible, a validation.

## Test

```bash
# from infra/
scripts/check.sh test modules/openai
```

Tests use a mocked provider: no Azure sign-in, nothing is created.
