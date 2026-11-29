# Every resource name comes from here. Because names are predictable, later
# roots can look resources up by name instead of reading each other's state.
locals {
  rc  = var.region_codes[var.location]
  p   = var.prefix
  z   = var.zone
  env = coalesce(var.environment, "none")

  # Shared by every environment in the zone (one network, one cluster).
  zone = {
    rg_landing    = "rg-${local.p}-${local.z}-landing-${local.rc}"
    rg_cluster    = "rg-${local.p}-${local.z}-cluster-${local.rc}"
    rg_edge       = "rg-${local.p}-${local.z}-edge"
    spoke_vnet    = "vnet-${local.p}-${local.z}-spoke-${local.rc}"
    aro_route     = "rt-${local.p}-${local.z}-aro-${local.rc}"
    aro_cluster   = "aro-${local.p}-${local.z}-${local.rc}"
    front_door    = "afd-${local.p}-${local.z}"
    subnet_master = "snet-aro-master"
    subnet_worker = "snet-aro-worker"
    subnet_pe     = "snet-private-endpoints"
  }

  # One set per environment (dev, uat, prod).
  env_scoped = {
    rg_core            = "rg-${local.p}-${local.env}-core-${local.rc}"
    key_vault          = "kv${local.p}${local.env}${local.rc}${var.unique_suffix}"
    audit_storage      = "st${local.p}${local.env}a${local.rc}${var.unique_suffix}"
    eventhub_namespace = "evhns-${local.p}-${local.env}-${local.rc}-${var.unique_suffix}"
    model_account      = "oai-${local.p}-${local.env}-${local.rc}-${var.unique_suffix}"
    gateway_identity   = "id-${local.p}-${local.env}-mcp-gateway-${local.rc}"
    apim_prefix        = "${local.p}-${local.env}"
    hub_mcp            = "mcp-exchanges"
    hub_llm            = "llm-audit"
  }
}
