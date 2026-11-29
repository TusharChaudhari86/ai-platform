# Stage 13: APIM LLM API

**Status:** planned. The code is written after stage 12 is applied and checked; names and settings below are the intended design and may change then.

Publishes the LLM path (plan D1): apps call APIM, APIM calls Azure OpenAI with its own identity.

| Item | Notes |
|---|---|
| API | `/ai/llm`, backend is the Azure OpenAI account from stage 7 |
| Token validation | Entra tokens for the platform API from stage 11; `scp` for users, `roles` for apps |
| Tiers | Products or policy fragments setting token limits per tier |
| Token limits and metrics | Tokens-per-minute limits and token usage metrics to App Insights |
| Backend authentication | APIM managed identity, no keys |
| Audit | Logger to the `llm-requests` hub |
| Kill switch | Named values `kill-switch-global` and `kill-switch-blocklist` (client IDs and server names), checked first (plan D13) |

## Depends on

Stages 7, 8, 10, 11 and 12.

## Decide at this stage

| Input | Notes |
|---|---|
| Tiers and limits | Tokens per minute per tier |
