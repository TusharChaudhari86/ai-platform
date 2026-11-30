# Shortest recovery window, so a destroyed vault can be recreated soon.
soft_delete_retention_days = 7

# Off in DEV so `terraform destroy` can purge the vault and free its name
# straight away. Production keeps it on (and it cannot be turned off later).
purge_protection_enabled = false

# Your public IP, so you can add secrets from the laptop. Same IP as
# 01-foundation.tfvars; update both when it changes.
key_vault_allowed_ips = ["198.51.100.11"]

# mcp-gateway on AKS reads secrets through the subnets' Key Vault service endpoint.
key_vault_allowed_subnets = ["aks_system", "aks_user"]
