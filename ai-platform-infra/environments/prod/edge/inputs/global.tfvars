# Values in <angle brackets> come from M0 inventory or the gate named beside them.
subscription_id      = "<prod-subscription-guid>"
tenant_id            = "<tenant-guid>"
apim_subscription_id = "<apim-subscription-guid>"
zone                 = "prod"
unique_suffix        = "<org-code>"

apim = {
  name                = "<prod-apim-name>"
  resource_group_name = "<prod-apim-resource-group>"
}

# G1: "apim" on a v2 tier; "application_gateway" with the edge team's gateway on a classic tier.
origin_mode    = "apim"
route_patterns = ["/ai/mcp/*"]

custom_domain = {
  host_name = "<mcp-prod.verified-domain>"
}

# G7: Anthropic's published egress range at the time of the M0 spike; confirm before applying.
allowed_source_cidrs = ["160.79.104.0/21"]

tags = {
  owner       = "ai-platform"
  env         = "prod"
  data-class  = "confidential"
  cost-centre = "<approved-code>"
}
