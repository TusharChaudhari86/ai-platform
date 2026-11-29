module "names" {
  source        = "../../modules/naming"
  environment   = var.environment
  location      = var.location
  unique_suffix = var.unique_suffix
}

locals {
  names       = module.names.names
  shared_tags = merge(var.tags, { env = module.names.zone })

  premium = var.registry_sku == "Premium"

  # Standard cannot restrict network access. Premium is public only for listed IPs.
  public_access = !local.premium || length(var.registry_allowed_ips) > 0
}

data "azurerm_client_config" "current" {}

# Created by stage 1; looked up by name (plan D17).
data "azurerm_resource_group" "shared" {
  name = local.names.rg_shared
}

# One registry per zone, shared by DEV and later UAT.
resource "azurerm_container_registry" "this" {
  name                = local.names.registry
  resource_group_name = data.azurerm_resource_group.shared.name
  location            = var.location
  sku                 = var.registry_sku
  tags                = local.shared_tags

  # Entra identities only: no admin user, no anonymous pull.
  admin_enabled          = false
  anonymous_pull_enabled = false

  # Rights are Azure roles on the whole registry (AcrPull, AcrPush).
  role_assignment_mode = "LegacyRegistryPermissions"

  public_network_access_enabled = local.public_access
  network_rule_bypass_option    = "AzureServices"
  network_rule_set = local.premium ? [{
    default_action = "Deny"
    ip_rule        = [for ip in var.registry_allowed_ips : { action = "Allow", ip_range = ip }]
  }] : []

  # Premium only: delete untagged manifests after 7 days; spread across zones.
  retention_policy_in_days = local.premium ? 7 : null
  zone_redundancy_enabled  = local.premium
}

# Whoever applies this stage can push images from the laptop until a pipeline exists.
resource "azurerm_role_assignment" "pusher" {
  scope                = azurerm_container_registry.this.id
  role_definition_name = "AcrPush"
  principal_id         = data.azurerm_client_config.current.object_id
}
