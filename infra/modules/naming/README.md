# naming

Computes every resource name from `environment`, `location` and `unique_suffix`. Creates nothing and needs no provider. Later stages use it to find earlier resources by name (plan D17).

| Input | Example | Effect |
|---|---|---|
| `environment` | `dev` | Environment group `rg-aiplat-dev-eus`; zone `nonprod` |
| `location` | `eastus` | Region code `eus` |
| `unique_suffix` | `acme` | Globally unique names such as `staiplatnonprodtfacme` |

DEV and UAT share the zone's shared group `rg-aiplat-nonprod-shared-eus`; production gets `rg-aiplat-prod-shared-eus` (plan D5, D16). Unknown regions and names over Azure's 24-character limit fail at plan time.

Names are added here as each stage needs them.

```bash
terraform init && terraform test   # 6 passed
```
