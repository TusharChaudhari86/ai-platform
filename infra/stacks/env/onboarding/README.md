# Stack: onboarding (environment)

Onboards applications from manifests in Git (plan D2). Each YAML file in `environments/<env>/onboarding/` describes one application; this stack grants what it asks for (plans D24, D25).

```yaml
name: team-app-name-dev          # lowercase letters, digits, hyphens
owner: owner@your-organisation   # who answers for the app
description: What the app does.
client_id: <the app's Entra client ID>     # or create_registration: true for platform test fixtures
llm_models: [gpt-5-mini]         # one app role per model: LLM.Invoke.gpt-5-mini
mcp_servers: [echo]              # one app role per server: MCP.Invoke.echo
sso_redirect_uris: [https://app.example/callback]  # optional: SSO frontend, see below
```

Models and servers must be listed in `platform_resources` in `environments/<env>/access.tfvars`, or the plan fails.

**Background apps** (no `sso_redirect_uris`) call as themselves (client credentials) and get exactly the app roles listed. APIM requires the role for the requested model or MCP server, so an app reaches nothing it did not ask for.

**SSO frontends** (`sso_redirect_uris` set) call only on behalf of a signed-in user. They get the delegated scopes (`llm.invoke`, `mcp.invoke`, admin consented) and **never app roles**: Entra refuses them a token of their own, so they cannot reach the platform without a user, and each user reaches only what their access groups grant. An application that needs both is onboarded as two registrations.

An SSO frontend the platform registers requires assignment: only members of the access groups that grant it (`sso_apps` in `environments/<env>/access.tfvars`, plan D24) can sign in. What they then reach (models, MCP servers) is decided by their other access groups. Apps that bring their own registration set "assignment required" themselves; the groups are still assigned.

Adding or changing a file is the onboarding request; removing it takes the access away on the next apply.

DEV onboards `aiplat-sample-app-dev`, a fixture the platform registers itself.

Needs: `identity`.

## Deploy

```bash
# from infra/
./tf dev onboarding test
./tf dev onboarding plan
./tf dev onboarding apply
./tf dev onboarding output
```

`plan` saves the plan; `apply` applies only that saved plan.

## Prove an app can use the platform

```bash
stacks/env/onboarding/test-app.sh dev
```

It creates a client secret that **expires after 1 day** and is piped straight into Key Vault (never printed, never in Terraform state), gets an app token, and calls both paths through APIM. Expected:

```text
   roles: LLM.Invoke.gpt-5-mini MCP.Invoke.echo
   LLM: HTTP 200, answer: app ok
   MCP echo: HTTP 200, caller seen by mcp-gateway: <the app's client ID>
```

The MCP call needs AKS running and the stand-in deployed (`gateway` stack). To block an app without removing it, add its client ID to the `kill-switch-blocklist` named value.
