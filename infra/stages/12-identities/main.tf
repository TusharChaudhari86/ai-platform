module "names" {
  source        = "../../modules/naming"
  environment   = var.environment
  location      = var.location
  unique_suffix = var.unique_suffix
}

locals {
  names = module.names.names
  tags  = merge(var.tags, { env = var.environment })

  # IDs built from names (plan D17). Built, not read, for the storage account:
  # reading it would call its data endpoint, which admits no laptop IP.
  rg_env_id       = "/subscriptions/${var.subscription_id}/resourceGroups/${local.names.rg_env}"
  key_vault_id    = "${local.rg_env_id}/providers/Microsoft.KeyVault/vaults/${local.names.key_vault}"
  event_hub_ids   = { for k, hub in local.names.event_hubs : k => "${local.rg_env_id}/providers/Microsoft.EventHub/namespaces/${local.names.event_hubs_namespace}/eventhubs/${hub}" }
  evidence_sa_id  = "${local.rg_env_id}/providers/Microsoft.Storage/storageAccounts/${local.names.evidence_storage}"
  container_ids   = { for c in [local.names.outbox_container, local.names.evidence_container] : c => "${local.evidence_sa_id}/blobServices/default/containers/${c}" }
  openai_id       = "${local.rg_env_id}/providers/Microsoft.CognitiveServices/accounts/${local.names.openai}"
  app_insights_id = "${local.rg_env_id}/providers/Microsoft.Insights/components/${local.names.app_insights}"
}

# Read for values only they know: the AKS OIDC issuer and APIM's identity.
data "azurerm_kubernetes_cluster" "this" {
  name                = local.names.aks
  resource_group_name = local.names.rg_env
}

data "azurerm_api_management" "this" {
  name                = local.names.apim
  resource_group_name = local.names.rg_shared
}

# --- mcp-gateway: workload identity on AKS ---------------------------------------

resource "azurerm_user_assigned_identity" "mcp_gateway" {
  name                = local.names.mcp_gateway_identity
  resource_group_name = local.names.rg_env
  location            = var.location
  tags                = local.tags
}

# Pods running as this service account get Entra tokens for the identity,
# without any secret.
resource "azurerm_federated_identity_credential" "mcp_gateway" {
  name                      = "aks-${var.mcp_gateway_namespace}-${var.mcp_gateway_service_account}"
  user_assigned_identity_id = azurerm_user_assigned_identity.mcp_gateway.id
  issuer                    = data.azurerm_kubernetes_cluster.this.oidc_issuer_url
  subject                   = "system:serviceaccount:${var.mcp_gateway_namespace}:${var.mcp_gateway_service_account}"
  audience                  = ["api://AzureADTokenExchange"]
}

locals {
  mcp_gateway_roles = {
    secrets   = { scope = local.key_vault_id, role = "Key Vault Secrets User" }
    audit     = { scope = local.event_hub_ids["mcp_exchanges"], role = "Azure Event Hubs Data Sender" }
    outbox    = { scope = local.container_ids[local.names.outbox_container], role = "Storage Blob Data Contributor" }
    telemetry = { scope = local.app_insights_id, role = "Monitoring Metrics Publisher" }
  }

  apim_roles = {
    models = { scope = local.openai_id, role = "Cognitive Services OpenAI User" }
    audit  = { scope = local.event_hub_ids["llm_requests"], role = "Azure Event Hubs Data Sender" }
  }
}

# Read server credentials, send MCP audit events, write the outbox, send telemetry.
resource "azurerm_role_assignment" "mcp_gateway" {
  for_each = local.mcp_gateway_roles

  scope                = each.value.scope
  role_definition_name = each.value.role
  principal_id         = azurerm_user_assigned_identity.mcp_gateway.principal_id
}

# --- APIM: call the models and log LLM requests with its own identity ------------

resource "azurerm_role_assignment" "apim" {
  for_each = local.apim_roles

  scope                = each.value.scope
  role_definition_name = each.value.role
  principal_id         = data.azurerm_api_management.this.identity[0].principal_id
}

# --- Evidence cannot be changed or deleted for the retention period -------------

resource "azurerm_storage_container_immutability_policy" "evidence" {
  storage_container_resource_manager_id = local.container_ids[local.names.evidence_container]
  immutability_period_in_days           = var.evidence_retention_days
  locked                                = var.evidence_policy_locked
}
