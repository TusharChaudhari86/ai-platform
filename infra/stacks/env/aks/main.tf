# The environment's private AKS cluster (plan D3) and the workload identity of
# mcp-gateway, which is bound to this cluster's OIDC issuer.
module "naming" {
  source          = "../../../modules/naming"
  zone            = var.zone
  environment     = var.environment
  location        = var.location
  subscription_id = var.subscription_id
  unique_token    = var.unique_token
}

locals {
  names    = module.naming.env
  ids      = module.naming.ids.env
  zone_ids = module.naming.ids.zone
  tags     = merge(var.tags, { env = var.environment })
}

module "aks" {
  source = "../../../modules/aks"

  name                        = local.names.aks
  resource_group_name         = local.names.resource_group
  location                    = var.location
  tags                        = local.tags
  tenant_id                   = var.tenant_id
  node_resource_group         = local.names.aks_node_group
  control_plane_identity_name = local.names.identities.aks
  kubelet_identity_name       = local.names.identities.aks_kubelet
  vnet_id                     = local.ids.vnet
  system_subnet_id            = local.ids.subnets["aks_system"]
  user_subnet_id              = contains(var.subnets, "aks_user") ? local.ids.subnets["aks_user"] : null
  registry_id                 = var.container_registry_enabled ? local.zone_ids.container_registry : null
  log_analytics_workspace_id  = var.container_insights_enabled ? local.zone_ids.log_analytics : null
  cluster_admin_principal_ids = var.operator_object_ids

  kubernetes_version  = var.kubernetes_version
  sku_tier            = var.aks_sku_tier
  system_node_pool    = var.system_node_pool
  user_node_pool      = var.user_node_pool
  outbound_type       = var.aks_outbound_type
  run_command_enabled = var.run_command_enabled

  private_cluster_enabled = var.private_cluster_enabled
  authorized_ip_ranges    = [for ip in var.operator_ips : strcontains(ip, "/") ? ip : "${ip}/32"]
}

# mcp-gateway reads server credentials, sends MCP and LLM audit events, writes
# its outbox, calls the models (plan D26) and sends telemetry; nothing else. Off
# until the service is deployed (mcp_gateway_identity_enabled).
module "mcp_gateway_identity" {
  source = "../../../modules/workload_identity"
  count  = var.mcp_gateway_identity_enabled ? 1 : 0

  name                = local.names.identities.mcp_gateway
  resource_group_name = local.names.resource_group
  location            = var.location
  tags                = local.tags
  oidc_issuer_url     = module.aks.oidc_issuer_url
  namespace           = var.mcp_gateway_namespace
  service_account     = var.mcp_gateway_service_account

  role_assignments = {
    secrets   = { scope = local.ids.key_vault, role = "Key Vault Secrets User" }
    audit     = { scope = local.ids.event_hubs["mcp_exchanges"], role = "Azure Event Hubs Data Sender" }
    llm_audit = { scope = local.ids.event_hubs["llm_requests"], role = "Azure Event Hubs Data Sender" }
    models    = { scope = local.ids.openai, role = "Cognitive Services OpenAI User" }
    outbox    = { scope = local.ids.outbox_container, role = "Storage Blob Data Contributor" }
    telemetry = { scope = local.ids.app_insights, role = "Monitoring Metrics Publisher" }
  }
}

# log-ingest (logging plan L3, L13, L14) reads both audit hubs with its own
# consumer group, re-sends outbox events to them, writes evidence blobs,
# checkpoints and rejects, and posts rows to the log data collection rule.
# Runs next to mcp-gateway, as its own service account. Off until deployed.
module "log_ingest_identity" {
  source = "../../../modules/workload_identity"
  count  = var.log_ingest_identity_enabled ? 1 : 0

  name                = local.names.identities.log_ingest
  resource_group_name = local.names.resource_group
  location            = var.location
  tags                = local.tags
  oidc_issuer_url     = module.aks.oidc_issuer_url
  namespace           = var.mcp_gateway_namespace
  service_account     = var.log_ingest_service_account

  role_assignments = {
    read_mcp      = { scope = local.ids.event_hubs["mcp_exchanges"], role = "Azure Event Hubs Data Receiver" }
    read_llm      = { scope = local.ids.event_hubs["llm_requests"], role = "Azure Event Hubs Data Receiver" }
    replay_mcp    = { scope = local.ids.event_hubs["mcp_exchanges"], role = "Azure Event Hubs Data Sender" }
    replay_llm    = { scope = local.ids.event_hubs["llm_requests"], role = "Azure Event Hubs Data Sender" }
    evidence      = { scope = local.ids.evidence_container, role = "Storage Blob Data Contributor" }
    outbox        = { scope = local.ids.outbox_container, role = "Storage Blob Data Contributor" }
    checkpoints   = { scope = local.ids.log_containers.checkpoints, role = "Storage Blob Data Contributor" }
    quarantine    = { scope = local.ids.log_containers.quarantine, role = "Storage Blob Data Contributor" }
    log_ingestion = { scope = local.ids.log_dcr, role = "Monitoring Metrics Publisher" }
  }
}

module "monitoring" {
  source = "../../../modules/monitoring"

  log_analytics_workspace_id = local.zone_ids.log_analytics
  diagnostic_setting_name    = module.naming.zone.diagnostic_setting

  diagnostics = {
    aks = { target_resource_id = module.aks.id, log_categories = var.diagnostic_log_categories }
  }

  alert_name_format         = local.names.alert_format
  alert_resource_group_name = local.names.resource_group
  action_group_id           = local.zone_ids.action_group
  tags                      = local.tags

  # Off in DEV (alerts_enabled = false); on by default for other environments.
  alerts = { for key, alert in {
    aks-nodenotready = {
      scope            = module.aks.id
      description      = "An AKS node has been NotReady for 15 minutes."
      metric_namespace = "Microsoft.ContainerService/managedClusters"
      metric_name      = "kube_node_status_condition"
      aggregation      = "Average"
      threshold        = 0
      window_size      = "PT15M"
      dimension        = { name = "status2", values = ["NotReady"] }
    }
  } : key => alert if var.alerts_enabled }
}

# The identity became optional; existing environments keep theirs.
moved {
  from = module.mcp_gateway_identity
  to   = module.mcp_gateway_identity[0]
}
