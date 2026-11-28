mock_provider "azurerm" {}

variables {
  name                = "afd-aiplat-nonprod"
  resource_group_name = "rg-aiplat-nonprod-edge"
  origins = {
    eastus = {
      host_name              = "apim-nonprod.azure-api.net"
      private_link_target_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-apim/providers/Microsoft.ApiManagement/service/apim-nonprod"
      private_link_location  = "eastus"
    }
  }
  custom_domain        = { host_name = "mcp-nonprod.example.test" }
  route_patterns       = ["/dev/ai/mcp/*", "/uat/ai/mcp/*"]
  allowed_source_cidrs = ["160.79.104.0/21"]
  tags                 = { owner = "ai-platform" }
}

run "waf_blocks_everything_outside_allowed_ranges" {
  command = plan

  assert {
    condition = (
      azurerm_cdn_frontdoor_firewall_policy.mcp.mode == "Prevention" &&
      one(azurerm_cdn_frontdoor_firewall_policy.mcp.custom_rule).action == "Block" &&
      one(one(azurerm_cdn_frontdoor_firewall_policy.mcp.custom_rule).match_condition).negation_condition &&
      one(one(azurerm_cdn_frontdoor_firewall_policy.mcp.custom_rule).match_condition).match_variable == "SocketAddr" &&
      one(one(azurerm_cdn_frontdoor_firewall_policy.mcp.custom_rule).match_condition).match_values == tolist(["160.79.104.0/21"])
    )
    error_message = "WAF must block any source outside the allowed ranges, in prevention mode."
  }
}

run "only_mcp_paths_over_https_to_private_origins" {
  command = plan

  assert {
    condition = (
      azurerm_cdn_frontdoor_route.mcp.supported_protocols == toset(["Https"]) &&
      azurerm_cdn_frontdoor_route.mcp.forwarding_protocol == "HttpsOnly" &&
      !azurerm_cdn_frontdoor_route.mcp.link_to_default_domain &&
      alltrue([for o in azurerm_cdn_frontdoor_origin.apim : length(o.private_link) == 1 && o.certificate_name_check_enabled])
    )
    error_message = "Route must be HTTPS-only on the custom domain, to origins reached only by Private Link."
  }

  assert {
    condition     = azurerm_cdn_frontdoor_profile.this.response_timeout_seconds == 240
    error_message = "Long timeout keeps streamed MCP responses open."
  }
}

run "rejects_non_mcp_route" {
  command = plan

  variables {
    route_patterns = ["/*"]
  }

  expect_failures = [var.route_patterns]
}
