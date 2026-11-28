locals {
  graph_permissions = {
    plan               = ["Application.Read.All"]
    "apply-gateway"    = ["Application.ReadWrite.OwnedBy"]
    "apply-onboarding" = ["Application.ReadWrite.OwnedBy"]
  }

  graph_grants = merge({}, [
    for id_key, id in local.identities : {
      for permission in try(local.graph_permissions[id.role], []) : "${id_key}|${permission}" => {
        identity   = id_key
        permission = permission
      }
    }
  ]...)
}

data "azuread_service_principal" "graph" {
  count = var.grant_graph_permissions ? 1 : 0

  client_id = "00000003-0000-0000-c000-000000000000"
}

# Onboarding's app role assignment mechanism is decided at G3 and is not granted here.
resource "azuread_app_role_assignment" "pipeline" {
  for_each = var.grant_graph_permissions ? local.graph_grants : {}

  app_role_id         = data.azuread_service_principal.graph[0].app_role_ids[each.value.permission]
  principal_object_id = azurerm_user_assigned_identity.pipeline[each.value.identity].principal_id
  resource_object_id  = data.azuread_service_principal.graph[0].object_id
}
