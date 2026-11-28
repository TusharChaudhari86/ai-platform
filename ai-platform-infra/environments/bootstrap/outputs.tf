output "state_account" {
  description = "State account and the backend settings each root uses."
  value = {
    name                = azurerm_storage_account.state.name
    resource_group_name = azurerm_storage_account.state.resource_group_name
    containers          = sort(keys(local.containers))
  }
}

output "pipeline_identities" {
  description = "Client and principal IDs of the pipeline identities, by role and region."
  value = {
    for key, identity in azurerm_user_assigned_identity.pipeline : key => {
      client_id    = identity.client_id
      principal_id = identity.principal_id
    }
  }
}

output "agent_pools" {
  description = "Agent scale sets and the Jenkins label each must be registered under."
  value       = { for location, region in module.ops_region : location => region.pools }
}

output "resource_groups" {
  description = "Resource groups created for the later roots."
  value       = { for key, rg in azurerm_resource_group.this : key => rg.name }
}

output "graph_grants_required" {
  description = "Microsoft Graph application permissions the identity team grants when grant_graph_permissions is false."
  value = var.grant_graph_permissions ? [] : [
    for key, grant in local.graph_grants : {
      identity     = local.identities[grant.identity].name
      principal_id = azurerm_user_assigned_identity.pipeline[grant.identity].principal_id
      permission   = grant.permission
    }
  ]
}

output "external_grants_required" {
  description = "Access this root cannot grant because another team owns the target."
  value = [
    { owner = "APIM owner", identity = "apply-gateway", access = "Custom role on each APIM instance: APIs, policy fragments, named values, backends, loggers, revisions" },
    { owner = "APIM owner", identity = "plan", access = "Reader on each APIM instance" },
    { owner = "Network", identity = "apply-infra and plan", access = "Reader on the hub VNet and central private DNS zones; peering from the hub to each operations and spoke VNet" },
    { owner = "Network", identity = "agents", access = "Firewall allow-list for Jenkins controller, GitLab, management.azure.com, login.microsoftonline.com, graph.microsoft.com, registry.terraform.io, releases.hashicorp.com, packages.microsoft.com, Ubuntu mirrors" },
    { owner = "Identity", identity = "apply-onboarding", access = "App role assignment mechanism from gate G3" },
    { owner = "Jenkins", identity = "agents", access = "Register each scale set under its jenkins-label tag; merge request jobs only on plan pools" },
  ]
}
