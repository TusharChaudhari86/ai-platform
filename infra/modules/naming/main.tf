# Microsoft Cloud Adoption Framework naming:
#   <type>-<workload>[-<role>]-<env or zone>-<region>
# Types that forbid hyphens (storage, registry) use the same parts unseparated.
# Every name in the platform comes from here; stacks find each other's
# resources by these names, never by reading another stack's state.
locals {
  w   = var.workload
  z   = var.zone
  e   = var.environment
  r   = var.region_codes[var.location]
  u   = var.unique_token
  uh  = var.unique_token == "" ? "" : "-${var.unique_token}"
  sub = "/subscriptions/${var.subscription_id}"

  # --- Zone: shared by the zone's environments ---------------------------------
  zone_names = {
    resource_group     = "rg-${local.w}-shared-${local.z}-${local.r}"
    state_storage      = "st${local.w}tf${local.z}${local.r}${local.u}"
    state_container    = "tfstate"
    container_registry = "cr${local.w}${local.z}${local.r}${local.u}"
    log_analytics      = "log-${local.w}-${local.z}-${local.r}"
    action_group       = "ag-${local.w}-${local.z}-${local.r}"
    action_group_short = "${local.w}-${substr(local.z, 0, 4)}" # shown in notifications, at most 12 characters
    budget             = "budget-${local.w}-${local.z}"
    diagnostic_setting = "diag-${local.w}-${local.z}-${local.r}"
    alert_format       = "alert-${local.w}-%s-${local.z}-${local.r}"

    # Usage, authentication and authorization logs (logging plan): custom
    # tables in the zone workspace, one per event kind; Environment is a column.
    log_tables = {
      edge          = "AiplatEdge_CL"
      gateway       = "AiplatGateway_CL"
      evidence      = "AiplatEvidence_CL"
      access_change = "AiplatAccessChange_CL"
      pipeline      = "AiplatPipeline_CL"
    }
  }

  zone_rg = "${local.sub}/resourceGroups/${local.zone_names.resource_group}"
  zone_ids = {
    resource_group     = local.zone_rg
    state_storage      = "${local.zone_rg}/providers/Microsoft.Storage/storageAccounts/${local.zone_names.state_storage}"
    container_registry = "${local.zone_rg}/providers/Microsoft.ContainerRegistry/registries/${local.zone_names.container_registry}"
    log_analytics      = "${local.zone_rg}/providers/Microsoft.OperationalInsights/workspaces/${local.zone_names.log_analytics}"
    action_group       = "${local.zone_rg}/providers/Microsoft.Insights/actionGroups/${local.zone_names.action_group}"
  }

  # --- Environment ---------------------------------------------------------------
  subnet_roles = {
    aks_system        = "aks-system"
    aks_user          = "aks-user"
    private_endpoints = "private-endpoints"
    apim              = "apim"
  }

  env_suffix = "${coalesce(local.e, "none")}-${local.r}"

  env_names = {
    resource_group       = "rg-${local.w}-${local.env_suffix}"
    aks_node_group       = "rg-${local.w}-aksnodes-${local.env_suffix}"
    vnet                 = "vnet-${local.w}-${local.env_suffix}"
    route_table          = "rt-${local.w}-${local.env_suffix}"
    subnets              = { for key, role in local.subnet_roles : key => "snet-${role}" }
    nsgs                 = { for key, role in local.subnet_roles : key => "nsg-${local.w}-${replace(role, "-", "")}-${local.env_suffix}" }
    app_insights         = "appi-${local.w}-${local.env_suffix}"
    key_vault            = "kv-${local.w}-${local.env_suffix}${local.uh}"
    event_hubs_namespace = "evhns-${local.w}-${local.env_suffix}${local.uh}"
    event_hubs = {
      mcp_exchanges = "evh-mcp-exchanges"
      llm_requests  = "evh-llm-requests"
    }
    evidence_storage   = "st${local.w}ev${coalesce(local.e, "none")}${local.r}${local.u}"
    evidence_container = "evidence"
    outbox_container   = "outbox"

    # Log pipeline (logging plan L3, L13): the consumer's group on the audit
    # hubs, its checkpoints and rejects, and the rule it ingests through.
    log_consumer_group        = "log-ingest"
    log_checkpoints_container = "log-checkpoints"
    log_quarantine_container  = "log-quarantine"
    log_dcr                   = "dcr-${local.w}-logs-${local.env_suffix}"
    openai                    = "oai-${local.w}-${local.env_suffix}${local.uh}"
    apim                      = "apim-${local.w}-${local.env_suffix}${local.uh}"
    apim_public_ip            = "pip-${local.w}-apim-${local.env_suffix}"
    aks                       = "aks-${local.w}-${local.env_suffix}"
    identities = {
      aks         = "id-${local.w}-aks-${local.env_suffix}"
      aks_kubelet = "id-${local.w}-akskubelet-${local.env_suffix}"
      mcp_gateway = "id-${local.w}-mcpgateway-${local.env_suffix}"
      log_ingest  = "id-${local.w}-logingest-${local.env_suffix}"
      apim        = "id-${local.w}-apim-${local.env_suffix}"
    }
    alert_format = "alert-${local.w}-%s-${local.env_suffix}"

    # Entra objects are tenant-wide: no type abbreviation and no region.
    platform_api     = "${local.w}-platform-api-${coalesce(local.e, "none")}"
    platform_api_uri = "api://${local.w}-platform-api-${coalesce(local.e, "none")}"
    vdi_client       = "${local.w}-vdi-client-${coalesce(local.e, "none")}"

    # Audience of the server tokens APIM obtains for mcp-gateway.
    mcp_gateway_api     = "${local.w}-mcp-gateway-${coalesce(local.e, "none")}"
    mcp_gateway_api_uri = "api://${local.w}-mcp-gateway-${coalesce(local.e, "none")}"

    # Federated credential on the platform API that trusts APIM's identity.
    token_exchange_credential = "apim-token-exchange"

    # Entra security groups that grant access to platform resources (models,
    # MCP servers, SSO frontends): <prefix>-<KEY>, for example RES-AIPLAT-DEV-LLM.
    res_group_prefix = "RES-${upper(local.w)}-${upper(coalesce(local.e, "none"))}"
  }

  env_rg      = "${local.sub}/resourceGroups/${local.env_names.resource_group}"
  env_vnet    = "${local.env_rg}/providers/Microsoft.Network/virtualNetworks/${local.env_names.vnet}"
  env_storage = "${local.env_rg}/providers/Microsoft.Storage/storageAccounts/${local.env_names.evidence_storage}"
  env_evhns   = "${local.env_rg}/providers/Microsoft.EventHub/namespaces/${local.env_names.event_hubs_namespace}"
  env_ids = {
    resource_group       = local.env_rg
    vnet                 = local.env_vnet
    subnets              = { for key, name in local.env_names.subnets : key => "${local.env_vnet}/subnets/${name}" }
    app_insights         = "${local.env_rg}/providers/Microsoft.Insights/components/${local.env_names.app_insights}"
    key_vault            = "${local.env_rg}/providers/Microsoft.KeyVault/vaults/${local.env_names.key_vault}"
    event_hubs_namespace = local.env_evhns
    event_hubs           = { for key, name in local.env_names.event_hubs : key => "${local.env_evhns}/eventhubs/${name}" }
    evidence_storage     = local.env_storage
    evidence_container   = "${local.env_storage}/blobServices/default/containers/${local.env_names.evidence_container}"
    outbox_container     = "${local.env_storage}/blobServices/default/containers/${local.env_names.outbox_container}"
    log_containers = {
      checkpoints = "${local.env_storage}/blobServices/default/containers/${local.env_names.log_checkpoints_container}"
      quarantine  = "${local.env_storage}/blobServices/default/containers/${local.env_names.log_quarantine_container}"
    }
    log_dcr    = "${local.env_rg}/providers/Microsoft.Insights/dataCollectionRules/${local.env_names.log_dcr}"
    openai     = "${local.env_rg}/providers/Microsoft.CognitiveServices/accounts/${local.env_names.openai}"
    apim       = "${local.env_rg}/providers/Microsoft.ApiManagement/service/${local.env_names.apim}"
    aks        = "${local.env_rg}/providers/Microsoft.ContainerService/managedClusters/${local.env_names.aks}"
    identities = { for key, name in local.env_names.identities : key => "${local.env_rg}/providers/Microsoft.ManagedIdentity/userAssignedIdentities/${name}" }
  }
}
