# app_onboarding

Turns one environment's onboarding manifests into Entra grants on the platform API (plan §6, §9.6). Owned by the `onboarding` root; creates no Azure resources.

| Manifest | Grant |
|---|---|
| App, `token_type: app_only` | App role assignments: `Mcp.Invoke` if `access.mcp`, `Llm.Invoke.Standard` or `Llm.Invoke.High` per `access.llm` |
| App, `token_type: delegated` | Pre-authorisation for exactly `mcp.invoke` and `llm.invoke.<tier>` as granted; users see no consent prompt and cannot get more |
| Server, `vendor_token` | User app role `Server.<name>` with a fixed ID; SailPoint assigns RES groups to it |
| Server, `on_behalf_of` | Delegated API permission on the downstream API; the identity team grants admin consent |

Manifest format and checks: [scripts/onboarding/README.md](../../scripts/onboarding/README.md). The pipeline runs the validator first; this module repeats the two cross-checks that would otherwise grant the wrong thing (unknown server, app-only app on an on-behalf-of server) as output preconditions. Disabled apps and apps in `excluded_app_keys` get nothing, and removing a file removes its grants.
