module "names" {
  source        = "../../modules/naming"
  environment   = var.environment
  location      = var.location
  unique_suffix = var.unique_suffix
}

locals {
  names       = module.names.names
  shared_tags = merge(var.tags, { env = module.names.zone })
}

# Created by stage 1 and stage 2; looked up by name (plan D17).
data "azurerm_resource_group" "shared" {
  name = local.names.rg_shared
}

data "azurerm_subnet" "apim" {
  name                 = local.names.subnets["apim"]
  virtual_network_name = local.names.vnet
  resource_group_name  = local.names.rg_env
}

# APIM in a VNet needs its own Standard public IP with a DNS label.
resource "azurerm_public_ip" "apim" {
  name                = local.names.apim_public_ip
  resource_group_name = data.azurerm_resource_group.shared.name
  location            = var.location
  sku                 = "Standard"
  allocation_method   = "Static"
  domain_name_label   = local.names.apim
  tags                = local.shared_tags
}

# One APIM per zone, the single entry point for LLM and MCP traffic (plan D4).
# APIs and policies come in stages 13 and 14.
resource "azurerm_api_management" "this" {
  name                = local.names.apim
  resource_group_name = data.azurerm_resource_group.shared.name
  location            = var.location
  sku_name            = var.apim_sku_name
  publisher_name      = var.publisher_name
  publisher_email     = var.publisher_email
  tags                = local.shared_tags

  # Calls Azure OpenAI and Event Hubs with this identity (rights in stage 12).
  identity {
    type = "SystemAssigned"
  }

  # In the VNet so it reaches private endpoints (stage 10) and AKS (stage 14).
  virtual_network_type = var.apim_virtual_network_type
  public_ip_address_id = azurerm_public_ip.apim.id

  virtual_network_configuration {
    subnet_id = data.azurerm_subnet.apim.id
  }

  # Reject management calls from API versions older than 2021-08-01, which
  # could read secrets without the newer access checks.
  min_api_version = "2021-08-01"

  # No old TLS versions or weak ciphers, towards clients or backends.
  security {
    frontend_ssl30_enabled     = false
    frontend_tls10_enabled     = false
    frontend_tls11_enabled     = false
    backend_ssl30_enabled      = false
    backend_tls10_enabled      = false
    backend_tls11_enabled      = false
    triple_des_ciphers_enabled = false
  }

  # The developer portal is not used; nobody can sign up.
  sign_up {
    enabled = false

    terms_of_service {
      enabled          = false
      consent_required = false
    }
  }
}
