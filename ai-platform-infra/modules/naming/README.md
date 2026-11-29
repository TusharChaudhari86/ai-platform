# naming

Single source of resource names (plan §7: roots find each other by deterministic names, not remote state). Pure locals; creates nothing.

| Output | Scope | Examples |
|---|---|---|
| `zone` | Trust zone and location | resource groups, spoke VNet, AKS cluster and its control-plane identity, registry, Front Door |
| `env` | Environment and location | core resource group, Key Vault, Event Hubs namespace, audit storage, model account, workload identities, APIM name prefix |

Resource group names must stay identical to those `environments/bootstrap` creates; the test checks this.

```hcl
module "names" {
  source        = "../../modules/naming"
  zone          = "nonprod"
  environment   = "dev"
  location      = "eastus"
  unique_suffix = "acme"
}
```
