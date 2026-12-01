resource "azurerm_cognitive_account" "openai" {
  name                  = var.name
  resource_group_name   = var.resource_group_name
  location              = var.location
  kind                  = "OpenAI"
  sku_name              = "S0"
  custom_subdomain_name = var.name
  tags                  = var.tags

  # Entra only: no API keys.
  local_auth_enabled = false

  # The account makes no outbound calls of its own.
  outbound_network_access_restricted = true

  # Firewall admits only the listed IPs and subnets. With neither, public
  # access is off and only a private endpoint could reach it.
  public_network_access_enabled = length(var.allowed_ips) + length(var.allowed_subnet_ids) > 0

  network_acls {
    default_action = "Deny"
    bypass         = "AzureServices"
    ip_rules       = var.allowed_ips

    dynamic "virtual_network_rules" {
      for_each = toset(var.allowed_subnet_ids)

      content {
        subnet_id = virtual_network_rules.value
      }
    }
  }

  identity {
    type = "SystemAssigned"
  }
}

resource "azurerm_cognitive_deployment" "this" {
  for_each = var.deployments

  name                 = each.key
  cognitive_account_id = azurerm_cognitive_account.openai.id

  # Stay on the chosen version until Azure retires it.
  version_upgrade_option = "OnceCurrentVersionExpired"

  model {
    format  = "OpenAI"
    name    = each.value.model_name
    version = each.value.model_version
  }

  sku {
    name     = each.value.sku_name
    capacity = each.value.capacity
  }
}

resource "azurerm_role_assignment" "openai_user" {
  for_each = toset(var.user_principal_ids)

  scope                = azurerm_cognitive_account.openai.id
  role_definition_name = "Cognitive Services OpenAI User"
  principal_id         = each.value
}
