# The environment's Entra objects: the platform API every caller requests a
# token for, the public client developer tools sign in with, and the
# mcp-gateway API APIM exchanges callers' tokens for. Tenant-wide;
# needs the Application Administrator role or higher.
module "naming" {
  source          = "../../../modules/naming"
  zone            = var.zone
  environment     = var.environment
  location        = var.location
  subscription_id = var.subscription_id
  unique_token    = var.unique_token
}

module "entra_platform_api" {
  source = "../../../modules/entra_platform_api"

  platform_api_name             = module.naming.env.platform_api
  identifier_uri                = module.naming.env.platform_api_uri
  vdi_client_name               = module.naming.env.vdi_client
  owner_object_ids              = var.operator_object_ids
  assigned_principal_object_ids = var.operator_object_ids
  preauthorize_azure_cli        = var.preauthorize_azure_cli
}

# Server tokens for mcp-gateway. The platform API is the forwarder: APIM holds
# its credential (a federated credential, added in the gateway stack).
module "entra_mcp_gateway_api" {
  source = "../../../modules/entra_mcp_gateway_api"

  name                          = module.naming.env.mcp_gateway_api
  identifier_uri                = module.naming.env.mcp_gateway_api_uri
  owner_object_ids              = var.operator_object_ids
  assigned_principal_object_ids = var.operator_object_ids

  forwarder = {
    client_id                   = module.entra_platform_api.client_id
    service_principal_object_id = module.entra_platform_api.service_principal_object_id
  }
}
