# Single source of resource names. Every stack derives names here, so roots can
# find each other's resources without reading remote state.
locals {
  rc  = var.region_codes[var.location]
  p   = var.prefix
  z   = var.zone
  env = var.environment == null ? "none" : var.environment

  zone_names = {
    rg_ops         = "rg-${local.p}-${local.z}-ops-${local.rc}"
    rg_landing     = "rg-${local.p}-${local.z}-landing-${local.rc}"
    rg_cluster     = "rg-${local.p}-${local.z}-cluster-${local.rc}"
    rg_edge        = "rg-${local.p}-${local.z}-edge"
    spoke_vnet     = "vnet-${local.p}-${local.z}-spoke-${local.rc}"
    aks_route      = "rt-${local.p}-${local.z}-aks-${local.rc}"
    acr            = "cr${local.p}${local.z}${var.unique_suffix}"
    log_analytics  = "log-${local.p}-${local.z}-${local.rc}"
    app_insights   = "appi-${local.p}-${local.z}-${local.rc}"
    aks_cluster    = "aks-${local.p}-${local.z}-${local.rc}"
    aks_identity   = "id-${local.p}-${local.z}-aks-${local.rc}"
    front_door     = "afd-${local.p}-${local.z}"
    subnet_system  = "snet-aks-system"
    subnet_user    = "snet-aks-user"
    subnet_private = "snet-private-endpoints"
  }

  env_names = {
    rg_core            = "rg-${local.p}-${local.env}-core-${local.rc}"
    key_vault          = "kv${local.p}${local.env}${local.rc}${var.unique_suffix}"
    eventhub_namespace = "evhns-${local.p}-${local.env}-${local.rc}-${var.unique_suffix}"
    audit_storage      = "st${local.p}${local.env}a${local.rc}${var.unique_suffix}"
    model_account      = "oai-${local.p}-${local.env}-${local.rc}-${var.unique_suffix}"
    capture_identity   = "id-${local.p}-${local.env}-capture-${local.rc}"
    gateway_identity   = "id-${local.p}-${local.env}-mcp-gateway-${local.rc}"
    ingest_identity    = "id-${local.p}-${local.env}-first-party-ingest-${local.rc}"
    namespace          = "${local.p}-${local.env}"
    apim_prefix        = "${local.p}-${local.env}"
    hub_mcp            = "mcp-exchanges"
    hub_llm            = "llm-audit"
    hub_first_party    = "first-party"
    container_outbox   = "outbox"
    container_evidence = "evidence"
  }
}
