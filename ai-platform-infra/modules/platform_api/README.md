# platform_api

Entra application for one environment's platform API (plan §9.4, D15), owned by the `gateway` root.

| Object | Detail |
|---|---|
| Application | v2 tokens, single tenant, no groups claim, identifier URI fixed after G7 |
| Delegated scopes | `mcp.invoke`, `llm.invoke.standard`, `llm.invoke.high`; admin consent only, granted to clients by pre-authorisation |
| App roles | `Mcp.Invoke`, `Llm.Invoke.Standard`, `Llm.Invoke.High` (applications); `Platform.User` (users) |
| Service principal | Assignment required |
| On-behalf-of trust | Federated credential per region trusting the gateway managed identity; no client secret anywhere |
| Clients | VDI public client with the WAM broker redirect; Claude connector client with Anthropic's callback URLs; both pre-authorised for `mcp.invoke` |

Scope and role IDs are `uuidv5` of a per-environment namespace, so they never change between applies and differ between environments.

The application is split into child resources so the `onboarding` root can own app role assignments, pre-authorisations for onboarded apps, per-server roles and downstream API permissions on the same application without overwriting this module (plan §7). Put the apply-onboarding identity in `owner_object_ids`.

A connector client secret, if the connector needs one (G7), is created by the identity team outside Terraform so it never enters state.
