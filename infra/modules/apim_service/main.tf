# APIM in a VNet needs its own Standard public IP with a DNS label.
resource "azurerm_public_ip" "apim" {
  name                = var.public_ip_name
  resource_group_name = var.resource_group_name
  location            = var.location
  sku                 = "Standard"
  allocation_method   = "Static"
  domain_name_label   = var.name
  tags                = var.tags
}

# The single entry point for LLM and MCP traffic of one environment (plan D4).
resource "azurerm_api_management" "this" {
  name                = var.name
  resource_group_name = var.resource_group_name
  location            = var.location
  sku_name            = var.sku_name
  publisher_name      = var.publisher_name
  publisher_email     = var.publisher_email
  tags                = var.tags

  # Calls Azure OpenAI and Event Hubs with this identity.
  identity {
    type = "SystemAssigned"
  }

  # In the VNet so it reaches service endpoints and AKS.
  virtual_network_type = var.virtual_network_type
  public_ip_address_id = azurerm_public_ip.apim.id

  virtual_network_configuration {
    subnet_id = var.subnet_id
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
