# The environment's Entra objects: the access groups (RES), the platform API
# every caller requests a token for, the public client developer tools sign in
# with, and the mcp-gateway API APIM exchanges callers' tokens for. Tenant-wide;
# needs the Application Administrator role or higher.
module "naming" {
  source          = "../../../modules/naming"
  zone            = var.zone
  environment     = var.environment
  location        = var.location
  subscription_id = var.subscription_id
  unique_token    = var.unique_token
}

# Access groups (RES): what each grants comes from access.tfvars; the access
# request process adds and removes members.
module "res_groups" {
  source = "../../../modules/res_groups"

  name_prefix      = module.naming.env.res_group_prefix
  groups           = var.res_groups
  owner_object_ids = var.operator_object_ids
}

module "entra_platform_api" {
  source = "../../../modules/entra_platform_api"

  platform_api_name             = module.naming.env.platform_api
  identifier_uri                = module.naming.env.platform_api_uri
  vdi_client_name               = module.naming.env.vdi_client
  owner_object_ids              = var.operator_object_ids
  assigned_principal_object_ids = var.operator_object_ids
  assigned_group_ids            = module.res_groups.group_ids
  group_membership_claims       = var.group_membership_claims
  preauthorize_azure_cli        = var.preauthorize_azure_cli
  llm_models                    = var.platform_resources.llm_models
  mcp_servers                   = var.platform_resources.mcp_servers
}

# An access group may grant only what the platform offers.
check "access_groups_grant_offered_resources" {
  assert {
    condition = alltrue(flatten([
      for key, g in var.res_groups : [
        [for m in g.llm_models : contains(var.platform_resources.llm_models, m)],
        [for s in g.mcp_servers : contains(var.platform_resources.mcp_servers, s)],
      ]
    ]))
    error_message = "An access group grants a model or MCP server missing from platform_resources in access.tfvars."
  }
}

# Server tokens for mcp-gateway. The platform API is the forwarder: APIM holds
# its credential (a federated credential, added in the gateway stack).
module "entra_mcp_gateway_api" {
  source = "../../../modules/entra_mcp_gateway_api"

  name                    = module.naming.env.mcp_gateway_api
  identifier_uri          = module.naming.env.mcp_gateway_api_uri
  owner_object_ids        = var.operator_object_ids
  group_membership_claims = var.group_membership_claims
  # Groups that grant an MCP server or a model: server tokens carry them, and
  # mcp-gateway checks them on both paths (D24, D26).
  assigned_group_ids = {
    for key, g in var.res_groups : key => module.res_groups.group_ids[key] if length(g.mcp_servers) + length(g.llm_models) > 0
  }

  forwarder = {
    client_id                   = module.entra_platform_api.client_id
    service_principal_object_id = module.entra_platform_api.service_principal_object_id
  }
}
