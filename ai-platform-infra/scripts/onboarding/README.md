# Manifest validation

`validate_manifests.py` validates the onboarding manifests of one environment (plan section 6) before the `onboarding` root plans. It runs on merge requests in the manifest repository and again before each plan. It needs Python 3.11 and PyYAML.

It reads `<root>/apps/<env>/*.yaml` and `<root>/servers/<env>/*.yaml` and checks:

- each file against the schema below, rejecting unknown keys; `app_key` and server `name` must equal the file name;
- booleans are `true` or `false` only, as Terraform's `yamldecode` reads them (`yes` is a string there);
- duplicate keys inside a file, `.yml` files that would be ignored;
- across files: unique `app_key`, server name and `client_id`; every `mcp_servers` entry has a server manifest in the same environment; an `app_only` app lists no `on_behalf_of` server.

The Terraform `onboarding` root reads the same field names. Do not rename them in one place only.

| App field | Rule |
|---|---|
| `app_key` | `^[a-z][a-z0-9-]{1,40}$`, immutable |
| `owner_group_id`, `client_id` | lowercase GUID |
| `token_type` | `delegated` or `app_only` |
| `access.llm` | `none`, `standard` or `high` |
| `access.mcp` | boolean |
| `mcp_servers` | list of server names; empty when `access.mcp` is false |
| `enabled` | boolean |

| Server field | Rule |
|---|---|
| `name` | `^[a-z][a-z0-9-]{1,30}$`; becomes `/ai/mcp/<name>` |
| `url` | https URL, no credentials |
| `location` | `spoke`, `datacentre` or `external` |
| `credential` | `{type: on_behalf_of, api_client_id: <guid>, scopes: [..]}` or `{type: vendor_token, secret_name: <key vault secret name>}` |
| `entitlement_role_display_name` | required for `vendor_token`, not allowed for `on_behalf_of` |
| `tools` | non-empty list of `{name, class: read \| write}` |
| `data_class` | `public`, `internal`, `confidential` or `restricted` |

`examples/` holds one app and server of each kind for `dev`.

## Usage

```bash
python3 scripts/onboarding/validate_manifests.py --env dev --root ../ai-platform-onboarding
python3 scripts/onboarding/validate_manifests.py --env prod --root ../ai-platform-onboarding \
  --entra-check --excluded-out excluded.json
```

`--entra-check` runs `az ad sp show --id <client_id>` (read-only, 30 second timeout) for each app, and only when every manifest is valid. An app whose client Entra reports as not found is printed as `EXCLUDED` and its `app_key` written to `--excluded-out`; it is not an error, so one deleted client does not block the others (plan section 5). Tell the owner group. If `az` fails for any other reason the script exits 2 and excludes nothing.

## Exit codes

| Code | Meaning |
|---|---|
| 0 | Valid (excluded apps, if any, are listed) |
| 1 | Invalid; each error names the file and field |
| 2 | Usage error, or the Entra lookup itself failed |

## Tests

```bash
scripts/.venv/bin/pytest scripts/onboarding/tests --cov=scripts/onboarding
```
