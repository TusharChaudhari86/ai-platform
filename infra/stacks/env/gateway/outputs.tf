output "gateway_url" {
  description = "Base URL of the environment's APIM gateway."
  value       = data.azurerm_api_management.this.gateway_url
}

output "llm_path" {
  description = "Path of the LLM API; append the Azure OpenAI path, for example /v1/chat/completions."
  value       = module.llm_api.path
}

output "mcp_paths" {
  description = "Path per MCP server."
  value       = module.mcp_api.paths
}

output "mcp_gateway_api_uri" {
  description = "Identifier URI of the mcp-gateway API; APIM obtains server tokens for it."
  value       = local.names.mcp_gateway_api_uri
}

output "platform_api_uri" {
  description = "Identifier URI callers request tokens for."
  value       = local.names.platform_api_uri
}

output "stub" {
  description = "What deploy-stub.sh needs to run the mcp-gateway stand-in."
  value = {
    resource_group     = local.names.resource_group
    aks_name           = local.names.aks
    registry_name      = module.naming.zone.container_registry
    apim_subnet_prefix = data.azurerm_subnet.apim.address_prefixes[0]
    servers            = { for name, server in local.mcp_servers : name => server.backend_url }

    # What the stand-in checks on every server token.
    tenant_id             = var.tenant_id
    gateway_api_client_id = data.azuread_application.mcp_gateway_api.client_id
    forwarder_client_id   = data.azuread_application.platform_api.client_id
    server_group_ids      = module.res_groups.mcp_server_group_ids
  }
}

output "test" {
  description = "What test-mcp.sh needs to check the MCP path end to end."
  value = {
    gateway_url           = data.azurerm_api_management.this.gateway_url
    apim_name             = local.names.apim
    resource_group        = local.names.resource_group
    aks_name              = local.names.aks
    platform_api_uri      = local.names.platform_api_uri
    gateway_api_client_id = data.azuread_application.mcp_gateway_api.client_id
    forwarder_client_id   = data.azuread_application.platform_api.client_id
    kill_switch           = module.kill_switch.named_values
    mcp_calls_per_minute  = var.mcp_calls_per_minute
    res_groups            = { for key, g in module.res_groups.groups : key => g.display_name }
  }
}

output "service" {
  description = "What the mcp-gateway repository's deploy script needs to run the governance gateway (plan D26). Names and IDs only, no secrets."
  value = {
    resource_group     = local.names.resource_group
    aks_name           = local.names.aks
    registry_name      = module.naming.zone.container_registry
    apim_subnet_prefix = data.azurerm_subnet.apim.address_prefixes[0]
    gateway_url        = var.mcp_gateway_url
    # MCP servers that go through the gateway, with the access groups that grant each.
    servers         = { for name, s in var.mcp_servers : name => { group_ids = lookup(module.res_groups.mcp_server_group_ids, name, []) } if s.backend_url == null }
    model_group_ids = module.res_groups.llm_model_group_ids

    tenant_id              = var.tenant_id
    gateway_api_client_id  = data.azuread_application.mcp_gateway_api.client_id
    gateway_identifier_uri = local.names.mcp_gateway_api_uri
    forwarder_client_id    = data.azuread_application.platform_api.client_id

    key_vault_url        = "https://${local.names.key_vault}.vault.azure.net/"
    key_vault_name       = local.names.key_vault
    event_hubs_namespace = "${local.names.event_hubs_namespace}.servicebus.windows.net"
    mcp_hub              = local.names.event_hubs["mcp_exchanges"]
    llm_hub              = local.names.event_hubs["llm_requests"]
    outbox_account_url   = "https://${local.names.evidence_storage}.blob.core.windows.net"
    outbox_container     = local.names.outbox_container
    openai_endpoint      = "https://${local.names.openai}.openai.azure.com"

    # log-ingest (logging plan L3, L13): its consumer group and containers.
    environment               = var.environment
    evidence_container        = local.names.evidence_container
    log_consumer_group        = local.names.log_consumer_group
    log_checkpoints_container = local.names.log_checkpoints_container
    log_quarantine_container  = local.names.log_quarantine_container
  }
}
