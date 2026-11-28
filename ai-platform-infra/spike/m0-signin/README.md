# M0 sign-in spike (gate G7)

Throwaway code. It exists to answer gate G7 in `plans/ai_platform_plan.md` §12 against the real Entra tenant, before the platform API's identifier URI is fixed (§6 "Known risk"). Never deploy it to production, never point it at real data, and delete everything in [Cleanup](#cleanup) when the gate is recorded.

## What the spike proves

| Case | Question | Plan reference |
|---|---|---|
| a | Claude Code on a VDI calls an Entra-protected MCP server with a token from a helper that uses the WAM broker (`headersHelper`) | §6 Clients, VDI developer tools |
| b | Claude Code's native OAuth works against Entra with a pre-registered client ID | fallback for (a) |
| c | The Claude Enterprise custom connector completes sign-in with a pre-registered client, one connector per server path | §6 Clients, D14 |
| d | Which identifier URI form avoids `AADSTS9010010` ("resource parameter doesn't match scopes") | §6 Known risk |

It does **not** prove: the APIM, Front Door or Private Link path; the gateway's on-behalf-of exchange (M3); deployment of the helper and managed settings through Intune and Group Policy; behaviour under Conditional Access policies other than the ones on the test users; token refresh over days; load; or the first-party ingest question in G7 (Purview), which this spike does not touch.

## What the documentation already says (read before testing)

These come from the sources at the end. The test matrix confirms or refutes them in the tenant.

1. **The resource value is the full server URL.** Claude clients send the RFC 8707 `resource` parameter set to the canonical MCP server URL, including the path, lowercase scheme and host, no trailing slash. Entra issues a token only if that exact value is an Application ID URI (`identifierUris`) on the API app; otherwise `AADSTS9010010` / `invalid_target`. The default `api://...` URI alone is not enough (Anthropic connector troubleshooting; Microsoft "Secure an MCP server with Entra ID"). **Prediction:** `api://<tenant-id>/ai-platform-dev` alone fails for cases b and c; the public HTTPS server URL works. Case a is unaffected, because MSAL requests a scope and sends no `resource`.
2. **Per-server paths need one identifier URI each.** With D14 (`/ai/mcp/<server>`), every server path is a different `resource`, so each path must be registered as its own identifier URI on the API app (or each server gets its own API app). That makes adding a server an Entra change as well. Identifier URIs must be unique in the tenant and must not end in `/`. Whether there is a maximum count of identifier URIs per app was **not found** in the docs read.
3. **HTTPS identifier URIs and token version.** HTTPS identifier URIs must be on a verified domain (or `*.onmicrosoft.com`) unless the API app issues v2.0 tokens (`api.requestedAccessTokenVersion = 2`), which exempts it from the identifier URI policy. Set v2 **before** adding the URL; once a non-compliant URI is present, the app cannot return to v1 without an admin exemption. For v2 tokens `aud` is the API app's client ID GUID, `iss` is `https://login.microsoftonline.com/<tenant>/v2.0`, `scp` holds the short scope name.
4. **`metadata.resource` must equal the URL the user enters** (including path). The stub serves RFC 9728 metadata at `/.well-known/oauth-protected-resource/ai/mcp/<server>` and points at it from every 401.
5. **Claude Code with a pre-registered client** uses `--client-id` (public client: no `--client-secret`) and a loopback redirect `http://localhost:<port>/callback`. Entra ignores the port on localhost redirect URIs, so registering `http://localhost/callback` covers every port; `--callback-port` pins it anyway.
6. **headersHelper** (confirmed): the command writes a JSON object of string pairs to stdout, runs in a shell, is killed after 10 seconds, runs at session start and reconnect, is not cached, and is re-run once on a 401/403 before the call is retried. When it returns `Authorization`, Claude Code does not fall back to OAuth. Helpers in project or local scope run only after the folder is trusted; user scope and managed MCP are not subject to that trust rule.
7. **claude.ai connector.** Custom connectors accept an OAuth client ID (and optional secret) under Advanced settings; without a secret Claude uses the client ID as a public client. Anthropic's docs list one hosted redirect URI, `https://claude.ai/api/mcp/auth_callback`. The plan's second URI, `https://claude.com/api/mcp/auth_callback`, is **not** in the docs read; register both as the plan says, it costs nothing. Claude uses only the first `authorization_servers` entry and needs a 401 (not 200) to start sign-in. Anthropic's outbound range is published as `160.79.104.0/21` (partly answers the G7 "source ranges" question; confirm on the IP address page at the time of the edge build).
8. **Entra metadata gap.** Entra's v2.0 discovery document (checked live on 2026-11-29 at the `organizations` endpoint) does not advertise `code_challenge_methods_supported`, which Anthropic's docs say an authorization server should. The versioned Entra authority `https://login.microsoftonline.com/<tenant>/oauth21/2026-08` does advertise `S256`, the `iss` response parameter and `client_id_metadata_document_supported`. The stub lets you switch the advertised authorization server to test both (rows B5, C6).
9. **Entra now supports Client ID Metadata Documents (public preview)** and lists Claude Code and Claude as tested clients. That is a possible alternative to pre-registered clients for b and c. It does not work with WAM, it is preview, and tenants that block user consent must add the CIMD client as an admin. The plan's §6 statement "Entra does not support dynamic client registration" stays true; CIMD is a different mechanism. Optional rows B6 and C7 cover it.
10. **MCP protocol version.** The current specification is 2026-07-28, which removes `initialize`, sessions and the GET stream (per-request `_meta`, `server/discover`). The stub is dual-era: it answers legacy `initialize` (2025-03-26 to 2025-11-25) and modern requests, and logs the JSON-RPC method so you can see which era each Claude client speaks. GET returns 405 (plan §5.2). DELETE returns 204 as the plan asks; note that 2026-07-28 says a modern-only server SHOULD answer DELETE with 405, which the gateway design should decide.

## Files

| File | Purpose |
|---|---|
| `server.py` | Starlette app: `/ai/mcp/<server>` (POST JSON-RPC, GET 405, DELETE 204), `/.well-known/oauth-protected-resource/ai/mcp/<server>`, `/healthz` |
| `auth.py` | Entra v2 token validation: RS256 via tenant JWKS (cached, refetched on TTL or unknown `kid`, rate-limited), `iss`, `tid`, `aud` (any of `API_AUDIENCES`), `exp`, `ver = 2.0`, then `scp` contains the scope or `roles` contains the role |
| `metadata.py` | RFC 9728 metadata document and `WWW-Authenticate` challenges |
| `mcp_protocol.py` | JSON-RPC: `initialize`, `notifications/*` (202), `server/discover`, `ping`, `tools/list` (one tool, `whoami`), `tools/call whoami` |
| `config.py` | Environment variables |
| `token_helper.py` | `headersHelper` for case a: MSAL Python with WAM, silent first, prints `{"Authorization": "Bearer ..."}` |
| `tests/` | 96 pytest tests (in-test RSA key and fake JWKS; no network) |

`whoami` returns `oid`, `tid`, `client_id` (`azp` or `appid`), `scp`, `roles`, `ver`, `aud`, `kind` (delegated or app_only) and the server name. It never returns or logs the token. Server logs carry one line per request: method, path, server, status, outcome reason (for rejections this may name the token version, issuer or audience value, which are what the spike measures), JSON-RPC method, and caller client ID.

## Entra app registrations (identity team)

Create these in the real tenant, named with an `aiplat-spike-` prefix so cleanup is unambiguous. `<host>` is the stub's public hostname (see [Running the stub](#running-the-stub)).

**1. API app `aiplat-spike-api`** (single tenant)

- Manifest: `api.requestedAccessTokenVersion = 2`. Save this first.
- Expose an API, delegated scope `mcp.invoke`, admin consent only.
- App role `Mcp.Invoke`, allowed member type Applications (for the optional app-only row).
- Identifier URIs, added in the phases the matrix calls for, not all at once:
  - Phase 1: `api://<tenant-id>/ai-platform-dev`
  - Phase 2: add `https://<host>/ai/mcp/stub`
  - Phase 3: add `https://<host>/ai/mcp/servicenow` (second server path; leave it out for row C4 first)
  - Row B4 only: `https://<host>` (origin without path, to test whether Entra matches a prefix)
- Enterprise application: Assignment required = Yes; assign the test users (or a test group with direct members). This also lets row A3 show that Entra refuses an unassigned user.
- Pre-authorise clients 2 and 3 for `mcp.invoke` (or grant admin consent on them), so no consent prompt appears.

**2. VDI public client `aiplat-spike-vdi`** (cases a and b)

- Platform "Mobile and desktop applications", redirect URIs:
  - `ms-appx-web://microsoft.aad.brokerplugin/<client-id>` (WAM; required by MSAL Python's broker)
  - `http://localhost/callback` (Claude Code native OAuth; port ignored by Entra)
- API permission: `aiplat-spike-api` / `mcp.invoke` (delegated), admin consent granted.

**3. Connector client `aiplat-spike-connector`** (case c)

- Platform "Web", redirect URIs `https://claude.ai/api/mcp/auth_callback` and `https://claude.com/api/mcp/auth_callback`.
- Client secret with the shortest practical expiry (7 days). Hand it to the Claude Enterprise Owner who adds the connector; do not store it anywhere else.
- API permission: `mcp.invoke` (delegated), admin consent granted.

**4. Optional app-only client `aiplat-spike-daemon`**: client secret, app role `Mcp.Invoke` assigned on the API. Used only for row E1.

## Running the stub

Python 3.11. The stub must be reachable over HTTPS: from the VDI for cases a and b, and from Anthropic's cloud for case c, which needs a public hostname that resolves to a globally routable IPv4 address with no redirects (Anthropic troubleshooting). Use a dev VM with a public IP and TLS-terminating proxy, or an HTTPS tunnel. A domain verified in the tenant is preferred; an unverified tunnel domain works for the identifier URI only because the API app issues v2 tokens.

```bash
cd ai-platform-infra/spike/m0-signin
python3.11 -m venv .venv
.venv/bin/pip install -r requirements.txt
.venv/bin/python -m pytest -q          # 96 passed

export TENANT_ID=<tenant-guid>
export API_AUDIENCES=<aiplat-spike-api client id>,api://<tenant-id>/ai-platform-dev
export PUBLIC_BASE_URL=https://<host>
export SERVERS=stub,servicenow
export SCOPE='{resource}/mcp.invoke'   # or api://<tenant-id>/ai-platform-dev/mcp.invoke (per matrix row)
export HOST=127.0.0.1 PORT=8000        # behind the TLS proxy or tunnel
.venv/bin/python server.py
```

| Variable | Default | Meaning |
|---|---|---|
| `TENANT_ID` | required | Tenant GUID |
| `API_AUDIENCES` | required | Accepted `aud` values, comma-separated. v2 tokens carry the API client ID; list the identifier URIs too in case a v1 token appears (it is then rejected for `ver`, with a clear log line) |
| `PUBLIC_BASE_URL` | required | Origin the clients use, no path; becomes `resource` in metadata |
| `SERVERS` | `stub` | Server names; each gets `/ai/mcp/<name>` |
| `SCOPE` | `{resource}/mcp.invoke` | Fully qualified scope advertised in metadata and in the 401 `scope`; `{resource}` expands to the server URL. The last path segment is the `scp` value required |
| `REQUIRED_ROLE` | `Mcp.Invoke` | App role accepted for app-only tokens |
| `AUTHORIZATION_SERVER` | `https://login.microsoftonline.com/<tenant>/v2.0` | `authorization_servers[0]` in metadata. Set to `.../<tenant>/oauth21/2026-08` for rows B5, C6 |
| `TOKEN_ISSUER`, `JWKS_URL` | v2.0 issuer, `.../<tenant>/discovery/v2.0/keys` | Override only if tokens from the `oauth21/2026-08` authority carry a different `iss` (the stub's log will say) |
| `ALLOWED_ORIGINS` | `https://claude.ai,https://claude.com` | Requests with any other `Origin` header get 403 (Streamable HTTP requirement); requests without `Origin` are allowed |
| `JWKS_TTL_SECONDS` | `3600` | Key cache lifetime |

Smoke check from the client network: `curl -i https://<host>/ai/mcp/stub -d '{}'` must return 401 with `WWW-Authenticate: Bearer resource_metadata=".../.well-known/oauth-protected-resource/ai/mcp/stub", scope="..."`, and that metadata URL must return 200.

## Client setup per case

**Case a (helper).** On one test VDI: Python 3.11 and `pip install "msal[broker]==1.39.0"`, copy `token_helper.py` to e.g. `C:\aiplat\`. First, from a terminal (not from Claude Code):

```powershell
py -3.11 C:\aiplat\token_helper.py --client-id <vdi-client-id> --tenant-id <tenant-guid> `
  --scope api://<tenant-id>/ai-platform-dev/mcp.invoke --check
```

`--check` prints `token_type`, `expires_in`, `scope` and `token_source` (expect `broker`), never the token. If silent sign-in fails, run once with `--allow-interactive` to see the WAM prompt and the AADSTS code. Then configure Claude Code at user scope (managed MCP is the production route; it is not part of this spike):

```json
{
  "mcpServers": {
    "aiplat-stub": {
      "type": "http",
      "url": "https://<host>/ai/mcp/stub",
      "headersHelper": "py -3.11 C:\\aiplat\\token_helper.py --client-id <vdi-client-id> --tenant-id <tenant-guid> --scope api://<tenant-id>/ai-platform-dev/mcp.invoke"
    }
  }
}
```

(`claude mcp add-json aiplat-stub '<the server object>' --scope user`.) In Claude Code, `/mcp` should show the server connected; ask Claude to call the `whoami` tool. The helper prints nothing on stdout when it fails, so Claude Code reports the connection as failed and the reason is on the helper's stderr.

**Case b (native OAuth, pre-registered client).** Without the helper:

```bash
claude mcp add --transport http --client-id <vdi-client-id> --callback-port 8765 \
  aiplat-stub-oauth https://<host>/ai/mcp/stub
```

Then `/mcp`, choose the server, authenticate in the browser. Record the AADSTS code if the browser shows one. `oauth.scopes` in the server config pins the requested scope if a row needs it.

**Case c (claude.ai connector).** A Claude Enterprise Owner adds a custom connector named `aiplat-stub` with URL `https://<host>/ai/mcp/stub`, and under Advanced settings enters the connector client ID and secret. Repeat as `aiplat-servicenow` for `https://<host>/ai/mcp/servicenow`. Authentication settings cannot be edited after adding; remove and re-add to change them. Connect, then ask Claude to call `whoami`. On failure, copy the `ofid_` reference from the error URL.

## Test matrix

Run rows in order; the identifier URI phase is the set registered on `aiplat-spike-api` at that moment. Expected results come from the documentation cited above; "unknown" means no source settles it.

| # | Case | Client and method | Identifier URIs registered | Stub `SCOPE` / `AUTHORIZATION_SERVER` | Expected | Actual |
|---|---|---|---|---|---|---|
| A1 | a | Claude Code + `token_helper.py` (WAM, silent) | Phase 1 (`api://` only) | `api://<tenant-id>/ai-platform-dev/mcp.invoke` / v2.0 | `whoami`: kind delegated, client_id = VDI client, `aud` = API client ID, ver 2.0 | |
| A2 | a | same, helper `--scope https://<host>/ai/mcp/stub/mcp.invoke` | Phase 2 | `{resource}/mcp.invoke` / v2.0 | Same as A1 | |
| A3 | a | helper as a user not assigned to the API | Phase 1 | as A1 | Entra refuses (AADSTS50105); helper exits 1; Claude Code shows connection failed | |
| A4 | a | helper with the WAM default account not the work account, no `--allow-interactive` | Phase 1 | as A1 | Helper fails fast with an AADSTS reason on stderr, within 10 s | |
| B1 | b | Claude Code `--client-id <vdi>` | Phase 1 | `api://.../mcp.invoke` / v2.0 | `AADSTS9010010` | |
| B2 | b | same | Phase 2 | `{resource}/mcp.invoke` / v2.0 | Sign-in completes; `whoami` works | |
| B3 | b | same | Phase 2 | `api://.../mcp.invoke` / v2.0 (resource is the https URI, scope uses the `api://` URI of the same app) | unknown; decides whether scope names can stay on `api://` | |
| B4 | b | same | Phase 1 + origin `https://<host>` only | `https://<host>/mcp.invoke` / v2.0 | `AADSTS9010010` (exact match including path) | |
| B5 | b | same | Phase 2 | `{resource}/mcp.invoke` / `.../oauth21/2026-08` | unknown; record token `iss` from the stub log | |
| B6 | b | Claude Code without `--client-id` (Entra CIMD preview), optional | Phase 2 | as B5 | Refused unless an admin added the Claude Code CIMD client | |
| C1 | c | Connector `aiplat-stub` | Phase 1 | `api://.../mcp.invoke` / v2.0 | `AADSTS9010010` | |
| C2 | c | same | Phase 2 | `{resource}/mcp.invoke` / v2.0 | Sign-in completes; `whoami`: client_id = connector client | |
| C3 | c | same, as B3 | Phase 2 | `api://.../mcp.invoke` / v2.0 | unknown (as B3) | |
| C4 | c | Connector `aiplat-servicenow` | Phase 2 (servicenow path not registered) | `{resource}/mcp.invoke` / v2.0 | `AADSTS9010010`: each server path needs its own identifier URI | |
| C5 | c | same | Phase 3 | `{resource}/mcp.invoke` / v2.0 | Sign-in completes; separate sign-in per connector | |
| C6 | c | `aiplat-stub` re-added | Phase 3 | `{resource}/mcp.invoke` / `.../oauth21/2026-08` | unknown | |
| C7 | c | `aiplat-stub` re-added without client ID (CIMD), optional | Phase 3 | as C6 | Refused unless an admin added the Claude CIMD client | |
| E1 | - | curl with a client-credentials token from `aiplat-spike-daemon` (`scope=api://<tenant-id>/ai-platform-dev/.default`) | Phase 1 | any | 200; `whoami` kind app_only, roles `Mcp.Invoke` | |
| E2 | - | curl with a token for another API (e.g. Graph) | any | any | 401 `invalid_token`, log names the audience | |

## Recording the G7 result

For every row record: date and time (UTC), tester, `claude --version` (or "claude.ai" and date), the identifier URIs and `requestedAccessTokenVersion` on the API app, the stub's `SCOPE` and `AUTHORIZATION_SERVER`, pass or fail, the AADSTS code with its correlation ID, or the claude.ai `ofid_` reference, the matching stub log line, and the `whoami` output (it holds no secrets). Do not paste tokens anywhere.

Then write the G7 result next to the gate in the plan (§12) as answers to its questions:

1. Does Claude Code accept a token from the helper? (A1-A4)
2. Does the connector complete sign-in with a pre-registered client and per-server paths? (C2, C4, C5)
3. Which identifier URI does that require? If B1/C1 fail and B2/C2 pass, the platform API needs the public gateway URL of **each server path** as an identifier URI, on a verified domain, with v2 tokens. If B3/C3 pass, scope names can stay on `api://<tenant-id>/ai-platform-dev` and only the per-path HTTPS URIs are added; if they fail, scopes must be requested under each server URL, which changes how §6 builds scope names.
4. Anthropic source ranges: the documented range, and whether the connector traffic seen in the stub's front-end logs came from it.
5. Which `authorization_servers` value to publish (rows B5, C6), and whether the plan should adopt or reject CIMD (B6, C7).

Leave the Purview ingest question of G7 open; this spike does not answer it.

## Cleanup

1. Remove the connectors from claude.ai; run `claude mcp remove aiplat-stub` and `claude mcp remove aiplat-stub-oauth` on the test machines; delete `C:\aiplat\` from the VDI.
2. Delete the client secrets, then the app registrations `aiplat-spike-api`, `aiplat-spike-vdi`, `aiplat-spike-connector`, `aiplat-spike-daemon`, and their enterprise applications. If a CIMD agent identity was added for B6/C7, remove it.
3. Stop the stub, the tunnel or dev VM, and any DNS record for `<host>`; delete the stub's logs once the result is recorded.
4. Delete `.venv/`. The code stays in the repository as the record of how G7 was tested.

## Unconfirmed

- Whether a scope under one identifier URI can be requested with `resource` set to a different identifier URI of the same app (B3/C3).
- Whether Claude clients refuse Entra's v2.0 metadata for lacking `code_challenge_methods_supported`, and which `iss` tokens from the `oauth21/2026-08` authority carry.
- Whether any limit applies to the number of identifier URIs per app.
- Whether Claude clients currently speak the 2026-07-28 protocol or the legacy `initialize` handshake (the stub log shows it).
- `https://claude.com/api/mcp/auth_callback` as a connector redirect URI (only `claude.ai` is documented).
- How the WAM prompt behaves when `--allow-interactive` runs inside `headersHelper` (no console window, 10-second limit); the helper is designed so that interactive use happens from a terminal only.
- Which shell Claude Code uses for `headersHelper` on Windows; the example uses the `py` launcher with absolute paths to avoid depending on it.
- Whether `claude mcp add-json` accepts `headersHelper` (it is documented for `.mcp.json`); if not, put the server object in the user config file directly.

## Sources (read 2026-11-29)

- Claude Code MCP: https://code.claude.com/docs/en/mcp (`headersHelper`, `--client-id`, `--callback-port`, `oauth` object, `authServerMetadataUrl`, `oauth.scopes`)
- Claude connector authentication: https://claude.com/docs/connectors/building/authentication.md
- Claude connector troubleshooting (Entra `AADSTS9010010` section): https://claude.com/docs/connectors/building/troubleshooting.md
- MCP authorization 2026-07-28: https://modelcontextprotocol.io/specification/latest/basic/authorization and https://modelcontextprotocol.io/specification/2026-07-28/basic/authorization/authorization-server-discovery.md
- MCP Streamable HTTP, versioning, discover, tools (2026-07-28): https://modelcontextprotocol.io/specification/2026-07-28/basic/transports/streamable-http, https://modelcontextprotocol.io/specification/2026-07-28/basic/lifecycle, https://modelcontextprotocol.io/specification/2026-07-28/server/discover, https://modelcontextprotocol.io/specification/2026-07-28/server/tools
- MCP lifecycle 2025-11-25 (legacy `initialize`): https://modelcontextprotocol.io/specification/2025-11-25/basic/lifecycle
- Entra access tokens and validation: https://learn.microsoft.com/en-us/entra/identity-platform/access-tokens
- Entra identifier URI restrictions: https://learn.microsoft.com/en-us/entra/identity-platform/identifier-uri-restrictions
- Entra redirect URI rules (localhost port): https://learn.microsoft.com/en-us/entra/identity-platform/reply-url
- Secure an MCP server with Entra ID: https://learn.microsoft.com/en-us/entra/agent-id/secure-mcp-server-with-entra-id
- Entra Client ID Metadata Documents (preview): https://learn.microsoft.com/en-us/entra/agent-id/client-id-metadata-documents
- MSAL Python with WAM: https://learn.microsoft.com/en-us/entra/msal/python/advanced/wam, plus the MSAL Python 1.39.0 source (`PublicClientApplication.acquire_token_interactive` with `prompt="none"` calls the broker's silent sign-in for the default OS account)
- Entra discovery documents fetched directly: `https://login.microsoftonline.com/organizations/v2.0/.well-known/openid-configuration` and `https://login.microsoftonline.com/organizations/oauth21/2026-08/.well-known/openid-configuration`
