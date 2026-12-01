# Onboarding manifests

One YAML file per application, per environment (`dev/`, later `uat/`, `prod/`). Stage 16 reads every file in the environment's folder and grants what it asks for (plan D2).

```yaml
name: team-app-name           # lowercase letters, digits, hyphens
owner: owner@example.org      # who answers for the app
description: What the app does.

# Either the app's existing Entra registration...
client_id: 00000000-0000-0000-0000-000000000000
# ...or, for platform test fixtures only, let the platform create one:
# create_registration: true

llm: true                     # LLM.Invoke.All on the platform API
mcp_servers: [echo]           # MCP.Invoke.All if any; mcp-gateway enforces which servers
```

Remove a file to take the access away again.
