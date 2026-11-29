resource "azurerm_container_registry" "this" {
  count = var.registry.mode == "create" ? 1 : 0

  name                          = local.names.acr
  location                      = var.location
  resource_group_name           = local.rg
  sku                           = "Premium"
  admin_enabled                 = false
  anonymous_pull_enabled        = false
  public_network_access_enabled = false
  export_policy_enabled         = false
  network_rule_bypass_option    = "None"
  # AcrPull for the AKS kubelet relies on classic RBAC; ABAC mode would ignore it.
  role_assignment_mode    = "LegacyRegistryPermissions"
  zone_redundancy_enabled = var.registry.zone_redundancy_enabled
  tags                    = var.tags

  dynamic "georeplications" {
    for_each = var.registry.geo_replication_locations

    content {
      location                        = georeplications.value
      zone_redundancy_enabled         = false
      global_endpoint_routing_enabled = true
    }
  }
}

data "azurerm_container_registry" "primary" {
  count = var.registry.mode == "replica" ? 1 : 0

  name                = module.primary_names.zone.acr
  resource_group_name = module.primary_names.zone.rg_landing
}

locals {
  registry_id = var.registry.mode == "create" ? azurerm_container_registry.this[0].id : data.azurerm_container_registry.primary[0].id
}

resource "azurerm_private_endpoint" "registry" {
  name                = "pe-${local.names.acr}-${module.names.region_code}"
  location            = var.location
  resource_group_name = local.rg
  subnet_id           = module.network.subnet_ids.private_endpoints
  tags                = var.tags

  private_service_connection {
    name                           = "psc-registry"
    private_connection_resource_id = local.registry_id
    subresource_names              = ["registry"]
    is_manual_connection           = false
  }

  dynamic "private_dns_zone_group" {
    for_each = var.registry.private_dns_zone_id == null ? [] : [var.registry.private_dns_zone_id]

    content {
      name                 = "central"
      private_dns_zone_ids = [private_dns_zone_group.value]
    }
  }
}

resource "azurerm_monitor_diagnostic_setting" "registry" {
  count = var.registry.mode == "create" ? 1 : 0

  name                       = "to-log-analytics"
  target_resource_id         = azurerm_container_registry.this[0].id
  log_analytics_workspace_id = local.workspace_id

  enabled_log {
    category_group = "audit"
  }
}
