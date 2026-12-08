# IDs and endpoints only. Entra IDs (tenant apps, groups) and APIM paths come
# from the reconciler's outputs file, ai-platform/admin-ui/state/<env>/outputs.json.

output "gateway_url" {
  description = "Base URL of the environment's APIM gateway."
  value       = data.azurerm_api_management.this.gateway_url
}

output "reconciler" {
  description = "Azure resources the admin UI's reconciler configures (APIM) or points at (Event Hubs, OpenAI), and the Entra names it uses."
  value = {
    subscription_id = var.subscription_id
    tenant_id       = var.tenant_id
    environment     = var.environment
    resource_group  = local.names.resource_group

    apim = {
      id           = data.azurerm_api_management.this.id
      name         = local.names.apim
      gateway_url  = data.azurerm_api_management.this.gateway_url
      principal_id = data.azurerm_api_management.this.identity[0].principal_id
      token_exchange_identity = {
        client_id    = data.azurerm_user_assigned_identity.apim_token_exchange.client_id
        principal_id = data.azurerm_user_assigned_identity.apim_token_exchange.principal_id
      }
    }
    mcp_gateway_url = var.mcp_gateway_url

    event_hubs_namespace = local.names.event_hubs_namespace
    event_hubs_endpoint  = "${local.names.event_hubs_namespace}.servicebus.windows.net"
    event_hubs           = { llm = local.names.event_hubs["llm_requests"], mcp = local.names.event_hubs["mcp_exchanges"] }
    openai_endpoint      = "https://${local.names.openai}.openai.azure.com"

    # Naming convention for the Entra objects the reconciler owns.
    entra_names = {
      platform_api              = local.names.platform_api
      platform_api_uri          = local.names.platform_api_uri
      vdi_client                = local.names.vdi_client
      mcp_gateway_api           = local.names.mcp_gateway_api
      mcp_gateway_api_uri       = local.names.mcp_gateway_api_uri
      token_exchange_credential = local.names.token_exchange_credential
      res_group_prefix          = local.names.res_group_prefix
    }
  }
}

output "stub" {
  description = "Azure side of what deploy-stub.sh needs to run the echo stand-in."
  value = {
    resource_group     = local.names.resource_group
    aks_name           = local.names.aks
    apim_subnet_prefix = data.azurerm_subnet.apim.address_prefixes[0]
  }
}

output "test" {
  description = "Azure side of what test-mcp.sh needs to check the MCP path end to end."
  value = {
    gateway_url    = data.azurerm_api_management.this.gateway_url
    apim_name      = local.names.apim
    resource_group = local.names.resource_group
    aks_name       = local.names.aks
  }
}

output "service" {
  description = "Azure side of what the mcp-gateway repository's deploy script needs (plan D26). Names and IDs only, no secrets. Entra IDs come from the reconciler's outputs file."
  value = {
    resource_group = local.names.resource_group
    aks_name       = local.names.aks
    # null: no zone registry; deploy.sh pushes to and AKS pulls from an external one.
    registry_name      = var.container_registry_enabled ? module.naming.zone.container_registry : null
    apim_subnet_prefix = data.azurerm_subnet.apim.address_prefixes[0]
    gateway_url        = var.mcp_gateway_url
    tenant_id          = var.tenant_id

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
