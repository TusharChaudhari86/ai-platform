# Every name comes from here, so later stages find earlier resources by name
# (plan D17). Names are added as stages need them.
locals {
  zone = var.environment == "prod" ? "prod" : "nonprod"
  rc   = var.region_codes[var.location]
  p    = var.prefix

  names = {
    # Plan D16: one group for this environment, one shared by the zone.
    rg_env    = "rg-${local.p}-${var.environment}-${local.rc}"
    rg_shared = "rg-${local.p}-${local.zone}-shared-${local.rc}"

    # Terraform state, one account per zone, in the shared group.
    state_storage   = "st${local.p}${local.zone}tf${var.unique_suffix}"
    state_container = "tfstate"

    # Stage 2: network, in the environment group.
    vnet        = "vnet-${local.p}-${var.environment}-${local.rc}"
    route_table = "rt-${local.p}-${var.environment}-${local.rc}"
    subnets     = { for key, short in local.subnet_short : key => "snet-${short}" }
    nsgs        = { for key, short in local.subnet_short : key => "nsg-${local.p}-${var.environment}-${local.rc}-${short}" }

    # Stage 3: one workspace per zone (shared group), one App Insights per environment.
    log_analytics = "log-${local.p}-${local.zone}-${local.rc}"
    app_insights  = "appi-${local.p}-${var.environment}-${local.rc}"

    # Stage 4: one registry per zone; letters and digits only, globally unique.
    registry = "acr${local.p}${local.zone}${var.unique_suffix}"

    # Stage 5: per environment; 3 to 24 characters, globally unique.
    key_vault = "kv-${local.p}-${var.environment}-${local.rc}-${var.unique_suffix}"

    # Stage 6: audit pipeline, per environment.
    event_hubs_namespace = "evhns-${local.p}-${var.environment}-${local.rc}-${var.unique_suffix}"
    event_hubs = {
      mcp_exchanges = "mcp-exchanges"
      llm_requests  = "llm-requests"
    }
    evidence_storage   = "st${local.p}${var.environment}ev${var.unique_suffix}"
    evidence_container = "evidence"
    outbox_container   = "outbox"

    # Stage 7: per environment; also the globally unique custom subdomain.
    openai = "oai-${local.p}-${var.environment}-${local.rc}-${var.unique_suffix}"

    # Stage 8: one APIM per zone, in the shared group; name is global.
    apim           = "apim-${local.p}-${local.zone}-${local.rc}-${var.unique_suffix}"
    apim_public_ip = "pip-${local.p}-${local.zone}-${local.rc}-apim"

    # Stage 9: AKS, per environment.
    aks                  = "aks-${local.p}-${var.environment}-${local.rc}"
    aks_node_rg          = "rg-${local.p}-${var.environment}-${local.rc}-aks-nodes"
    aks_identity         = "id-${local.p}-${var.environment}-${local.rc}-aks"
    aks_kubelet_identity = "id-${local.p}-${var.environment}-${local.rc}-aks-kubelet"

    # Stage 11: Entra objects are tenant-wide; the environment is in the name.
    platform_api     = "${local.p}-${var.environment}-platform-api"
    platform_api_uri = "api://${local.p}-${var.environment}-platform-api"
    vdi_client       = "${local.p}-${var.environment}-vdi-client"

    # Stage 12: workload identity for mcp-gateway.
    mcp_gateway_identity = "id-${local.p}-${var.environment}-${local.rc}-mcp-gateway"
  }

  # Subnet keys used by every stage that looks a subnet up.
  subnet_short = {
    aks_system        = "aks-system"
    aks_user          = "aks-user"
    private_endpoints = "private-endpoints"
    apim              = "apim"
  }
}
