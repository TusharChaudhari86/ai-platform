# Operator identities and role scopes from Microsoft's managed identity table for
# OpenShift 4.19 (no BYO NSG, no NAT gateway, route table in use, no disk
# encryption set). Names vary by minor version; check before an upgrade.
locals {
  operators = {
    "aro-operator"             = { role = "Azure Red Hat OpenShift Service Operator", scopes = ["master", "worker", "route"] }
    "cloud-controller-manager" = { role = "Azure Red Hat OpenShift Cloud Controller Manager", scopes = ["master", "worker", "route"] }
    "cloud-network-config"     = { role = "Azure Red Hat OpenShift Network Operator", scopes = ["vnet"] }
    "disk-csi-driver"          = { role = "Azure Red Hat OpenShift Disk Storage Operator", scopes = [] }
    "file-csi-driver"          = { role = "Azure Red Hat OpenShift File Storage Operator", scopes = ["vnet", "route"] }
    "image-registry"           = { role = "Azure Red Hat OpenShift Image Registry Operator", scopes = ["vnet"] }
    "ingress"                  = { role = "Azure Red Hat OpenShift Cluster Ingress Operator", scopes = ["master", "worker"] }
    "machine-api"              = { role = "Azure Red Hat OpenShift Machine API Operator", scopes = ["master", "worker", "route"] }
  }

  scope_ids = {
    vnet   = var.network.vnet_id
    master = var.network.master_subnet_id
    worker = var.network.worker_subnet_id
    route  = var.network.route_table_id
  }

  operator_assignments = merge({}, [
    for operator, spec in local.operators : {
      for scope in spec.scopes : "${operator}|${scope}" => { operator = operator, role = spec.role, scope = local.scope_ids[scope] }
    }
  ]...)
}

resource "azurerm_user_assigned_identity" "cluster" {
  name                = "id-${var.name}-cluster"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags
}

resource "azurerm_user_assigned_identity" "operator" {
  for_each = local.operators

  name                = "id-${var.name}-${each.key}"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags
}

resource "azurerm_role_assignment" "operator" {
  for_each = local.operator_assignments

  scope                = each.value.scope
  role_definition_name = each.value.role
  principal_id         = azurerm_user_assigned_identity.operator[each.value.operator].principal_id
  principal_type       = "ServicePrincipal"
}

# The cluster identity creates federated credentials on every operator identity.
resource "azurerm_role_assignment" "cluster_federation" {
  for_each = local.operators

  scope                = azurerm_user_assigned_identity.operator[each.key].id
  role_definition_name = "Azure Red Hat OpenShift Federated Credential"
  principal_id         = azurerm_user_assigned_identity.cluster.principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "resource_provider" {
  for_each = {
    vnet  = var.network.vnet_id
    route = var.network.route_table_id
  }

  scope                = each.value
  role_definition_name = "Network Contributor"
  principal_id         = var.resource_provider_object_id
  principal_type       = "ServicePrincipal"
}
