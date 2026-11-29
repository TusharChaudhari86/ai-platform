# Stage 7: models

**Status:** planned. The code is written after stage 6 is applied and checked; names and settings below are the intended design and may change then.

Creates DEV's Azure OpenAI account and model deployments. Only APIM will call it (plan D1); its access is granted in stage 12.

| Resource | Name in DEV | Group | Notes |
|---|---|---|---|
| Azure OpenAI account | `oai-aiplat-dev-eus-tdc` | `rg-aiplat-dev-eus` | S0, custom subdomain |
| Model deployment | from tfvars | — | One deployment, small quota in DEV |

## Settings

- Local (key) authentication off; callers use Entra.
- Public network access off; APIM reaches it through the private endpoint in stage 10.
- System-assigned identity on.

## Depends on

Stage 1. Provider `Microsoft.CognitiveServices` registered, and Azure OpenAI quota in East US for the chosen model.

## Decide at this stage

| Input | Example |
|---|---|
| Model and version | An approved chat model available in East US |
| Deployment type | Standard (regional) or Global Standard |
| Capacity | Thousands of tokens per minute, within your quota |
