output "profile_id" {
  description = "Front Door profile ID."
  value       = azurerm_cdn_frontdoor_profile.this.id
}

output "endpoint_host_name" {
  description = "Front Door endpoint host; the custom domain CNAMEs to it."
  value       = azurerm_cdn_frontdoor_endpoint.mcp.host_name
}

output "custom_domain_validation_token" {
  description = "TXT value that proves ownership of the custom domain."
  value       = azurerm_cdn_frontdoor_custom_domain.mcp.validation_token
}
