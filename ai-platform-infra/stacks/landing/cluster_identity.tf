# AKS control-plane identity. Created here, one apply before the cluster, so the
# network team can grant Private DNS Zone Contributor on the central
# privatelink.<region>.azmk8s.io zone before AKS checks it at creation.
resource "azurerm_user_assigned_identity" "aks_control_plane" {
  name                = local.names.aks_identity
  location            = var.location
  resource_group_name = local.rg
  tags                = var.tags
}

# VNet scope, not just the node subnets: with a custom private DNS zone, AKS links
# the zone to the spoke VNet itself (Microsoft Learn, private clusters, hub and
# spoke with custom DNS). The VNet scope also covers the subnets for nodes and the
# internal load balancer. Route table for userDefinedRouting egress.
resource "azurerm_role_assignment" "aks_network" {
  for_each = {
    spoke_vnet  = module.network.vnet_id
    route_table = module.network.route_table_id
  }

  scope                = each.value
  role_definition_name = "Network Contributor"
  principal_id         = azurerm_user_assigned_identity.aks_control_plane.principal_id
  principal_type       = "ServicePrincipal"
}
