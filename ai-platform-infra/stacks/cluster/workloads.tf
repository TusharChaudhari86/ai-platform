# Workload identities live in each environment's core resource group, federated
# to that environment's namespace on this cluster (plan §4, §9.3).
module "env_names" {
  source   = "../../modules/naming"
  for_each = toset(var.environments)

  zone          = var.zone
  environment   = each.key
  location      = var.location
  unique_suffix = var.unique_suffix
}

data "azurerm_key_vault" "env" {
  for_each = toset(var.environments)

  name                = module.env_names[each.key].env.key_vault
  resource_group_name = module.env_names[each.key].env.rg_core
}

data "azurerm_eventhub" "env" {
  for_each = { for pair in setproduct(var.environments, ["hub_mcp", "hub_first_party"]) : "${pair[0]}|${pair[1]}" => { env = pair[0], hub = pair[1] } }

  name                = module.env_names[each.value.env].env[each.value.hub]
  namespace_name      = module.env_names[each.value.env].env.eventhub_namespace
  resource_group_name = module.env_names[each.value.env].env.rg_core
}

data "azurerm_storage_account" "audit" {
  for_each = toset(var.environments)

  name                = module.env_names[each.key].env.audit_storage
  resource_group_name = module.env_names[each.key].env.rg_core
}

locals {
  workloads = merge([
    for env in var.environments : {
      "${env}|mcp-gateway" = {
        env             = env
        identity_name   = module.env_names[env].env.gateway_identity
        service_account = "mcp-gateway"
        roles = {
          vault    = { scope = data.azurerm_key_vault.env[env].id, role_definition_name = "Key Vault Secrets User" }
          mcp-hub  = { scope = data.azurerm_eventhub.env["${env}|hub_mcp"].id, role_definition_name = "Azure Event Hubs Data Sender" }
          outbox   = { scope = "${data.azurerm_storage_account.audit[env].id}/blobServices/default/containers/${module.env_names[env].env.container_outbox}", role_definition_name = "Storage Blob Data Contributor" }
          evidence = { scope = "${data.azurerm_storage_account.audit[env].id}/blobServices/default/containers/${module.env_names[env].env.container_evidence}", role_definition_name = "Storage Blob Data Contributor" }
        }
      }
      "${env}|first-party-ingest" = {
        env             = env
        identity_name   = module.env_names[env].env.ingest_identity
        service_account = "first-party-ingest"
        roles = {
          vault           = { scope = data.azurerm_key_vault.env[env].id, role_definition_name = "Key Vault Secrets User" }
          first-party-hub = { scope = data.azurerm_eventhub.env["${env}|hub_first_party"].id, role_definition_name = "Azure Event Hubs Data Sender" }
        }
      }
    }
  ]...)
}

module "workload_identity" {
  source   = "../../modules/workload_identity"
  for_each = local.workloads

  name                = each.value.identity_name
  location            = var.location
  resource_group_name = module.env_names[each.value.env].env.rg_core
  federation = {
    issuer_url      = module.aro.oidc_issuer_url
    namespace       = module.env_names[each.value.env].env.namespace
    service_account = each.value.service_account
  }
  role_assignments = each.value.roles
  tags             = var.tags
}
