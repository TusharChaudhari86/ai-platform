data "azurerm_role_definition" "delegable" {
  for_each = toset(flatten(values(var.delegable_roles)))

  name  = each.key
  scope = "/subscriptions/${var.subscription_id}"
}

locals {
  subscription_scope = "/subscriptions/${var.subscription_id}"

  # Resource-group roles per pipeline role.
  rg_role_matrix = {
    "apply-infra"   = { role = "Contributor", purposes = ["landing", "cluster", "core"] }
    "apply-gateway" = { role = "Reader", purposes = ["landing", "cluster", "core", "edge"] }
    "apply-edge"    = { role = "Contributor", purposes = ["edge"] }
  }

  rg_assignments = merge({}, [
    for id_key, id in local.identities : {
      for rg_key, rg in local.resource_groups : "${id_key}|${rg_key}" => {
        identity = id_key
        role     = local.rg_role_matrix[id.role].role
        rg       = rg_key
      } if contains(keys(local.rg_role_matrix), id.role) && contains(try(local.rg_role_matrix[id.role].purposes, []), rg.purpose)
    }
  ]...)

  delegation_assignments = merge({}, [
    for id_key, id in local.identities : {
      for rg_key, rg in local.resource_groups : "${id_key}|${rg_key}" => { identity = id_key, rg = rg_key, purpose = rg.purpose }
      if id.role == "apply-infra" && contains(["landing", "cluster", "core"], rg.purpose)
    }
  ]...)

  state_writer_assignments = merge({}, [
    for container, spec in local.containers : {
      for id_key, id in local.identities : "${container}|${id_key}" => { container = container, identity = id_key }
      if id.role == spec.writer
    }
  ]...)

  delegable_role_guids = {
    for purpose, names in var.delegable_roles : purpose => join(", ", sort([for name in names : data.azurerm_role_definition.delegable[name].role_definition_id]))
  }

  # Role Based Access Control Administrator, limited to the listed roles and to
  # service principals, for both creating and deleting assignments.
  delegation_conditions = {
    for purpose, guids in local.delegable_role_guids : purpose => <<-EOT
    (
     (
      !(ActionMatches{'Microsoft.Authorization/roleAssignments/write'})
     )
     OR
     (
      @Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {${guids}}
      AND
      @Request[Microsoft.Authorization/roleAssignments:PrincipalType] ForAnyOfAnyValues:StringEqualsIgnoreCase {'ServicePrincipal'}
     )
    )
    AND
    (
     (
      !(ActionMatches{'Microsoft.Authorization/roleAssignments/delete'})
     )
     OR
     (
      @Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {${guids}}
      AND
      @Resource[Microsoft.Authorization/roleAssignments:PrincipalType] ForAnyOfAnyValues:StringEqualsIgnoreCase {'ServicePrincipal'}
     )
    )
    EOT
  }
}

resource "azurerm_role_assignment" "plan_reader" {
  for_each = { for key, id in local.identities : key => id if id.role == "plan" }

  scope                = local.subscription_scope
  role_definition_name = "Reader"
  principal_id         = azurerm_user_assigned_identity.pipeline[each.key].principal_id
  principal_type       = "ServicePrincipal"
}

# Plans run with -lock=false; a saved plan fails on apply if state moved on.
resource "azurerm_role_assignment" "plan_state_reader" {
  for_each = { for key, id in local.identities : key => id if id.role == "plan" }

  scope                = azurerm_storage_account.state.id
  role_definition_name = "Storage Blob Data Reader"
  principal_id         = azurerm_user_assigned_identity.pipeline[each.key].principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "state_writer" {
  for_each = local.state_writer_assignments

  scope                = azurerm_storage_container.state[each.value.container].id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_user_assigned_identity.pipeline[each.value.identity].principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "resource_group" {
  for_each = local.rg_assignments

  scope                = azurerm_resource_group.this[each.value.rg].id
  role_definition_name = each.value.role
  principal_id         = azurerm_user_assigned_identity.pipeline[each.value.identity].principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "delegated_rbac_admin" {
  for_each = local.delegation_assignments

  scope                = azurerm_resource_group.this[each.value.rg].id
  role_definition_name = "Role Based Access Control Administrator"
  principal_id         = azurerm_user_assigned_identity.pipeline[each.value.identity].principal_id
  principal_type       = "ServicePrincipal"
  condition            = local.delegation_conditions[each.value.purpose]
  condition_version    = "2.0"
}

resource "azurerm_role_assignment" "bootstrap_admins" {
  scope                = azurerm_storage_container.state["bootstrap"].id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = var.bootstrap_admin_group_object_id
  principal_type       = "Group"
}
