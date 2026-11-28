resource "azurerm_private_endpoint" "state" {
  name                = "pe-${local.base_name}-state-blob"
  location            = var.location
  resource_group_name = var.resource_group_name
  subnet_id           = azurerm_subnet.private_endpoints.id
  tags                = var.tags

  private_service_connection {
    name                           = "psc-state-blob"
    private_connection_resource_id = var.state_account_id
    subresource_names              = ["blob"]
    is_manual_connection           = false
  }

  dynamic "private_dns_zone_group" {
    for_each = var.blob_private_dns_zone_id == null ? [] : [var.blob_private_dns_zone_id]

    content {
      name                 = "central-blob"
      private_dns_zone_ids = [private_dns_zone_group.value]
    }
  }

  depends_on = [azurerm_subnet_network_security_group_association.private_endpoints]
}
