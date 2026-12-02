output "group_ids" {
  description = "Object ID of each group, by key."
  value       = local.group_ids
}

output "groups" {
  description = "Name, object ID and grants of each group, by key."
  value = {
    for key, id in local.group_ids : key => {
      display_name = "${var.name_prefix}-${key}"
      object_id    = id
      llm_models   = var.groups[key].llm_models
      mcp_servers  = var.groups[key].mcp_servers
      sso_apps     = var.groups[key].sso_apps
    }
  }
}

output "llm_model_group_ids" {
  description = "For each model, the IDs of the groups that grant it."
  value = {
    for m in distinct(flatten([for g in var.groups : g.llm_models])) :
    m => [for key, g in var.groups : local.group_ids[key] if contains(g.llm_models, m)]
  }
}

output "mcp_server_group_ids" {
  description = "For each MCP server, the IDs of the groups that grant it."
  value = {
    for s in distinct(flatten([for g in var.groups : g.mcp_servers])) :
    s => [for key, g in var.groups : local.group_ids[key] if contains(g.mcp_servers, s)]
  }
}

output "sso_app_group_ids" {
  description = "For each SSO frontend (manifest name), the IDs of the groups that grant it."
  value = {
    for a in distinct(flatten([for g in var.groups : g.sso_apps])) :
    a => [for key, g in var.groups : local.group_ids[key] if contains(g.sso_apps, a)]
  }
}
