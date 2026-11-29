# Stage 8: API Management

**Status:** planned. The code is written after stage 7 is applied and checked; names and settings below are the intended design and may change then.

Creates the zone's APIM instance, the single entry point for LLM and MCP traffic (plan D4). APIs and policies are added in stages 13 and 14.

| Resource | Name in DEV | Group | Notes |
|---|---|---|---|
| API Management | `apim-aiplat-nonprod-eus-tdc` | `rg-aiplat-nonprod-shared-eus` | Shared by DEV and later UAT |

## Settings

- System-assigned managed identity, used to call Azure OpenAI and Event Hubs (rights in stage 12).
- Legacy TLS versions and ciphers off.
- Developer portal not used.

## Depends on

Stages 1, 2 and 3. Provider `Microsoft.ApiManagement` registered.

## Decide at this stage

| Input | Notes |
|---|---|
| Tier | Developer: cheapest, no SLA, can be placed in the VNet, takes 30 to 60 minutes to create. Basic v2: cannot reach private backends. Standard v2: VNet integration, higher cost. APIM must reach the private Azure OpenAI endpoint and `mcp-gateway` on AKS, which rules out Basic v2 unless those stay public in DEV |
| Network placement | Spare subnet `10.20.3.0/24` from stage 2, if the tier needs one |
| Publisher name and email | A team mailbox, not a personal one |
