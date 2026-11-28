# Values in <angle brackets> come from M0 inventory or the gate named beside them.
subscription_id      = "<nonprod-subscription-guid>"
tenant_id            = "<tenant-guid>"
apim_subscription_id = "<apim-subscription-guid>"
environment          = "uat"
zone                 = "nonprod"
unique_suffix        = "<org-code>"

# G7 decides this form; scope names are built on it and are costly to change later.
identifier_uri = "api://<tenant-guid>/ai-platform-uat"

apim = {
  name                = "<nonprod-apim-name>"
  resource_group_name = "<nonprod-apim-resource-group>"
}
path_prefix = "uat"
regions     = ["eastus"]

# M2: leave disabled. M3: enable after the cluster stack, with the gateway route on the private ingress.
mcp = {
  enabled     = false
  backend_url = null # "https://mcp-gateway.apps.<cluster-domain>/ai/mcp"
}

# Principal ID of id-aiplat-nonprod-apply-onboarding-eus from the bootstrap output.
owner_object_ids = {
  onboarding = "<apply-onboarding-principal-id>"
}
