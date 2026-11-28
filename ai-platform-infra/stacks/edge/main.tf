data "azurerm_api_management" "this" {
  provider = azurerm.apim

  name                = var.apim.name
  resource_group_name = var.apim.resource_group_name
}

module "names" {
  source        = "../../modules/naming"
  zone          = var.zone
  location      = data.azurerm_api_management.this.location
  unique_suffix = var.unique_suffix
}

locals {
  apim_host = trimprefix(data.azurerm_api_management.this.gateway_url, "https://")

  origins = var.origin_mode == "apim" ? {
    apim = {
      host_name              = local.apim_host
      private_link_target_id = data.azurerm_api_management.this.id
      private_link_location  = data.azurerm_api_management.this.location
      target_type            = "Gateway"
      priority               = 1
    }
    } : {
    appgw = {
      host_name              = var.application_gateway.host_name
      private_link_target_id = var.application_gateway.id
      private_link_location  = var.application_gateway.location
      target_type            = var.application_gateway.frontend_ip_configuration_name
      priority               = 1
    }
  }
}

module "edge" {
  source               = "../../modules/public_edge"
  name                 = module.names.zone.front_door
  resource_group_name  = module.names.zone.rg_edge
  origins              = local.origins
  custom_domain        = var.custom_domain
  route_patterns       = var.route_patterns
  allowed_source_cidrs = var.allowed_source_cidrs
  tags                 = var.tags
}
