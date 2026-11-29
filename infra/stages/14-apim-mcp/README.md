# Stage 14: APIM MCP API

**Status:** planned. The code is written after stage 13 is applied and checked; names and settings below are the intended design and may change then.

Publishes the MCP path: one APIM path per MCP server (plan D14), all sent to `mcp-gateway` on AKS, which captures, checks policy and calls the server (plan D8).

| Item | Notes |
|---|---|
| APIs | `/ai/mcp/<server>`, one per approved server |
| Backend | `mcp-gateway` internal load balancer in the DEV VNet |
| Token validation | Same as stage 13 |
| Kill switch | Same named values as stage 13 |

## Depends on

Stages 8, 9, 11 and 12, and `mcp-gateway` running on AKS (deployed outside this repo). APIM must be able to reach the AKS internal load balancer; this depends on the tier chosen in stage 8. Open item G9 (Varonis limits and timeout) is tested here.

## Decide at this stage

| Input | Notes |
|---|---|
| First MCP servers | Names and upstream URLs |
