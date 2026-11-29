module "names" {
  source        = "../../modules/naming"
  environment   = var.environment
  location      = var.location
  unique_suffix = var.unique_suffix
}

locals {
  names = module.names.names
  tags  = merge(var.tags, { env = var.environment })
}

data "azurerm_client_config" "current" {}

# Created by stage 1; looked up by name (plan D17).
data "azurerm_resource_group" "env" {
  name = local.names.rg_env
}

# Holds the credentials mcp-gateway uses for upstream MCP servers (plan D8).
# Terraform writes no secrets here.
resource "azurerm_key_vault" "this" {
  name                = local.names.key_vault
  resource_group_name = data.azurerm_resource_group.env.name
  location            = var.location
  tenant_id           = var.tenant_id
  sku_name            = "standard"
  tags                = local.tags

  # Azure roles only; no access policies.
  rbac_authorization_enabled = true

  soft_delete_retention_days = var.soft_delete_retention_days
  purge_protection_enabled   = var.purge_protection_enabled

  # Not used by VMs, disk encryption or ARM templates.
  enabled_for_deployment          = false
  enabled_for_disk_encryption     = false
  enabled_for_template_deployment = false

  # Public only for the listed IPs; otherwise reachable only through the
  # private endpoint added in stage 10.
  public_network_access_enabled = length(var.key_vault_allowed_ips) > 0

  network_acls {
    default_action = "Deny"
    bypass         = "AzureServices"
    ip_rules       = var.key_vault_allowed_ips
  }
}

# Whoever applies this stage can add and read secrets; mcp-gateway gets
# read-only access in stage 12.
resource "azurerm_role_assignment" "secrets_officer" {
  scope                = azurerm_key_vault.this.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = data.azurerm_client_config.current.object_id
}
