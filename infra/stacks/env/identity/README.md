# identity (retired stack)

Terraform no longer owns any Entra object. The platform API, the mcp-gateway
API, the VDI client, the access groups (RES), app roles and onboarded apps are
created and changed by the local admin UI's reconciler
([`ai-platform/admin-ui`](../../../../admin-ui)) from
`admin-ui/config/<env>/{platform,access}.yaml`.

This folder keeps only `grant_access.py`, the DEV stand-in for the access
request process, because other tools (the `ai-platform-simulation` backend)
load it from here. It reads the groups from the reconciler's
`admin-ui/state/<env>/outputs.json` and the audit hub from the gateway stack's
`service` output.

```bash
# from infra/: grant, then revoke; every change is sent as an access-change event
stacks/env/identity/grant_access.py dev jdoe@your-organisation LLM,MCP --reason TICKET-1
stacks/env/identity/grant_access.py dev jdoe@your-organisation MCP --remove --reason TICKET-2
```

A member added here is not in `access.yaml`; the next Plan in the admin UI
shows it as a difference. Prefer the admin UI for lasting changes.

Tests (no Azure):

```bash
# from infra/
scripts/check.sh py
```
