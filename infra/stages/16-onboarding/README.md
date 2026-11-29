# Stage 16: onboarding

**Status:** planned. The code is written after stage 15 is applied and checked; names and settings below are the intended design and may change then.

Onboards the first application (plan D2): a manifest in Git describes the app, and Terraform grants its access in Entra and APIM.

| Item | Notes |
|---|---|
| Manifest | One YAML file per app: client ID, owner, tier, which paths and MCP servers |
| Entra grants | App role assignment on the platform API for the app's service principal |
| APIM | Product or tier membership |

## Depends on

Stages 11, 13 and 14.

## Decide at this stage

| Input | Notes |
|---|---|
| First app | Its Entra client ID, owner and tier |
