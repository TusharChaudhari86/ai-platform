resource "azurerm_cdn_frontdoor_firewall_policy" "mcp" {
  name                = "${replace(var.name, "-", "")}waf"
  resource_group_name = var.resource_group_name
  sku_name            = "Premium_AzureFrontDoor"
  mode                = "Prevention"
  enabled             = true
  tags                = var.tags

  # Anything not from the allowed ranges is blocked before managed rules run.
  # SocketAddr is the connecting IP; RemoteAddr would trust a client-sent
  # X-Forwarded-For header and could be spoofed.
  custom_rule {
    name     = "AllowOnlyListedSources"
    type     = "MatchRule"
    action   = "Block"
    priority = 1
    enabled  = true

    match_condition {
      match_variable     = "SocketAddr"
      operator           = "IPMatch"
      negation_condition = true
      match_values       = var.allowed_source_cidrs
    }
  }

  managed_rule {
    type    = "Microsoft_DefaultRuleSet"
    version = "2.1"
    action  = "Block"
  }

  managed_rule {
    type    = "Microsoft_BotManagerRuleSet"
    version = "1.1"
    action  = "Block"
  }
}

resource "azurerm_cdn_frontdoor_security_policy" "mcp" {
  name                     = "mcp-waf"
  cdn_frontdoor_profile_id = azurerm_cdn_frontdoor_profile.this.id

  security_policies {
    firewall {
      cdn_frontdoor_firewall_policy_id = azurerm_cdn_frontdoor_firewall_policy.mcp.id

      association {
        patterns_to_match = ["/*"]

        domain {
          cdn_frontdoor_domain_id = azurerm_cdn_frontdoor_custom_domain.mcp.id
        }
      }
    }
  }
}
