# Stage 15: monitoring

**Status:** planned. The code is written after stage 14 is applied and checked; names and settings below are the intended design and may change then.

Sends every resource's logs to the workspace from stage 3 and adds alerts.

| Item | Notes |
|---|---|
| Diagnostic settings | Key Vault, Event Hubs, both storage accounts, Azure OpenAI, APIM, registry, AKS |
| Network | VNet flow logs |
| Alerts | APIM errors, Event Hubs throttling and Capture failures, AKS node health, audit outbox growing |
| Action group | Where alerts go |
| Budget | Monthly budget alert on the DEV and shared groups |

## Depends on

All phase B stages. Keep the 100 MB daily cap in mind: verbose categories can use it up early in the day.

## Decide at this stage

| Input | Notes |
|---|---|
| Alert recipients | A team mailbox or channel |
| Monthly budget | For DEV |
