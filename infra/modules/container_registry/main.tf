locals {
  premium = var.sku == "Premium"

  # Standard cannot restrict network access. Premium is public only for listed IPs.
  public_access = !local.premium || length(var.allowed_ips) > 0
}

resource "azurerm_container_registry" "this" {
  name                = var.name
  resource_group_name = var.resource_group_name
  location            = var.location
  sku                 = var.sku
  tags                = var.tags

  # Entra identities only: no admin user, no anonymous pull.
  admin_enabled          = false
  anonymous_pull_enabled = false

  # Rights are Azure roles on the whole registry (AcrPull, AcrPush).
  role_assignment_mode = "LegacyRegistryPermissions"

  public_network_access_enabled = local.public_access
  network_rule_bypass_option    = "AzureServices"
  network_rule_set = local.premium ? [{
    default_action = "Deny"
    ip_rule        = [for ip in var.allowed_ips : { action = "Allow", ip_range = ip }]
  }] : []

  # Premium only: delete untagged manifests after 7 days; spread across zones.
  retention_policy_in_days = local.premium ? 7 : null
  zone_redundancy_enabled  = local.premium
}

resource "azurerm_role_assignment" "pusher" {
  for_each = toset(var.pusher_principal_ids)

  scope                = azurerm_container_registry.this.id
  role_definition_name = "AcrPush"
  principal_id         = each.value
}
