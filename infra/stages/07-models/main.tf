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

# Subnets from stage 2 with the matching service endpoint; looked up by name.
data "azurerm_subnet" "allowed" {
  for_each = toset(var.openai_allowed_subnets)

  name                 = local.names.subnets[each.key]
  virtual_network_name = local.names.vnet
  resource_group_name  = local.names.rg_env
}

# Only APIM calls this in normal use (plan D1); its rights come in stage 12.
resource "azurerm_cognitive_account" "openai" {
  name                  = local.names.openai
  resource_group_name   = data.azurerm_resource_group.env.name
  location              = var.location
  kind                  = "OpenAI"
  sku_name              = "S0"
  custom_subdomain_name = local.names.openai
  tags                  = local.tags

  # Entra only: no API keys.
  local_auth_enabled = false

  # The account makes no outbound calls of its own.
  outbound_network_access_restricted = true

  # Firewall admits only the listed IPs and subnets (APIM). With neither,
  # public access is off and only a private endpoint could reach it.
  public_network_access_enabled = length(var.openai_allowed_ips) + length(var.openai_allowed_subnets) > 0

  network_acls {
    default_action = "Deny"
    bypass         = "AzureServices"
    ip_rules       = var.openai_allowed_ips

    dynamic "virtual_network_rules" {
      for_each = data.azurerm_subnet.allowed

      content {
        subnet_id = virtual_network_rules.value.id
      }
    }
  }

  identity {
    type = "SystemAssigned"
  }
}

resource "azurerm_cognitive_deployment" "this" {
  for_each = var.model_deployments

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

# Whoever applies this stage can call the models with an Entra token, to test.
resource "azurerm_role_assignment" "openai_user" {
  scope                = azurerm_cognitive_account.openai.id
  role_definition_name = "Cognitive Services OpenAI User"
  principal_id         = data.azurerm_client_config.current.object_id
}
