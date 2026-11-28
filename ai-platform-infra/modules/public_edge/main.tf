resource "azurerm_cdn_frontdoor_profile" "this" {
  name                     = var.name
  resource_group_name      = var.resource_group_name
  sku_name                 = "Premium_AzureFrontDoor"
  response_timeout_seconds = 240
  tags                     = var.tags
}

resource "azurerm_cdn_frontdoor_endpoint" "mcp" {
  name                     = "${var.name}-mcp"
  cdn_frontdoor_profile_id = azurerm_cdn_frontdoor_profile.this.id
  tags                     = var.tags
}

resource "azurerm_cdn_frontdoor_origin_group" "apim" {
  name                     = "apim"
  cdn_frontdoor_profile_id = azurerm_cdn_frontdoor_profile.this.id
  session_affinity_enabled = false

  health_probe {
    protocol            = "Https"
    request_type        = "GET"
    path                = var.health_probe_path
    interval_in_seconds = 60
  }

  load_balancing {
    sample_size                 = 4
    successful_samples_required = 3
  }
}

# Private Link only: the origin owner approves each connection (plan §9.5).
resource "azurerm_cdn_frontdoor_origin" "apim" {
  for_each = var.origins

  name                           = each.key
  cdn_frontdoor_origin_group_id  = azurerm_cdn_frontdoor_origin_group.apim.id
  host_name                      = each.value.host_name
  origin_host_header             = each.value.host_name
  certificate_name_check_enabled = true
  priority                       = each.value.priority
  enabled                        = true

  private_link {
    private_link_target_id = each.value.private_link_target_id
    location               = each.value.private_link_location
    target_type            = each.value.target_type
    request_message        = "AI Platform Front Door ${var.name}"
  }
}

resource "azurerm_cdn_frontdoor_custom_domain" "mcp" {
  name                     = replace(var.custom_domain.host_name, ".", "-")
  cdn_frontdoor_profile_id = azurerm_cdn_frontdoor_profile.this.id
  host_name                = var.custom_domain.host_name
  dns_zone_id              = var.custom_domain.dns_zone_id

  tls {
    certificate_type = "ManagedCertificate"
    minimum_version  = "TLS12"
  }
}

resource "azurerm_cdn_frontdoor_route" "mcp" {
  name                            = "mcp"
  cdn_frontdoor_endpoint_id       = azurerm_cdn_frontdoor_endpoint.mcp.id
  cdn_frontdoor_origin_group_id   = azurerm_cdn_frontdoor_origin_group.apim.id
  cdn_frontdoor_origin_ids        = [for origin in azurerm_cdn_frontdoor_origin.apim : origin.id]
  cdn_frontdoor_custom_domain_ids = [azurerm_cdn_frontdoor_custom_domain.mcp.id]
  patterns_to_match               = var.route_patterns
  supported_protocols             = ["Https"]
  forwarding_protocol             = "HttpsOnly"
  https_redirect_enabled          = false
  link_to_default_domain          = false
}
