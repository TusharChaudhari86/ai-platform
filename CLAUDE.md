# ai_platform

## Purpose

Learning and experimentation only, in a personal Azure subscription. Not a production system.

## Cost rule

- **Always choose the cheapest option** for every Azure resource: tier, SKU, node size, node count, retention, replication, add-ons.
- If the cheapest option cannot do what the stage needs (for example it cannot reach a private backend), use the next cheapest that can, and say why in the stage README.
- Before adding anything that bills while idle (APIM, AKS nodes, Event Hubs, Premium SKUs), state the approximate monthly cost.
- Keep production-grade settings as variables, so the same code can be reused with stronger values later; DEV tfvars set the cheap values.

## tfvars values rule

- **Never put dummy or placeholder values in `.tfvars`** (`example.com` emails, `changeme`, `xxx`, `<your-value>`, "replace with ..." comments). Resources get created with whatever is there.
- If a real value is needed and not known (email, domain, object ID, IP range, tenant-specific name), **ask the user for it before writing the tfvars**.
- Secrets still never go in tfvars; use Key Vault or environment variables.
