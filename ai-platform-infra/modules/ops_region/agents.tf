resource "azurerm_linux_virtual_machine_scale_set" "pool" {
  for_each = var.pools

  name                            = "vmss-${var.name_prefix}-${var.zone}-${each.key}-${var.region_code}"
  computer_name_prefix            = "${var.zone}-${each.key}-"
  location                        = var.location
  resource_group_name             = var.resource_group_name
  sku                             = var.agent.sku
  instances                       = each.value.instances
  zones                           = var.agent.zones
  admin_username                  = var.agent.admin_username
  disable_password_authentication = true
  encryption_at_host_enabled      = var.agent.encryption_at_host_enabled
  secure_boot_enabled             = true
  vtpm_enabled                    = true
  overprovision                   = false
  upgrade_mode                    = "Manual"
  source_image_id                 = var.agent.source_image_id
  tags                            = merge(var.tags, { jenkins-label = "${var.name_prefix}-${var.zone}-${each.key}" })

  custom_data = base64encode(templatefile("${path.module}/cloud-init.yaml.tftpl", {
    terraform_version = var.agent.terraform_version
    java_package      = var.agent.java_package
  }))

  admin_ssh_key {
    username   = var.agent.admin_username
    public_key = var.agent.admin_ssh_public_key
  }

  dynamic "source_image_reference" {
    for_each = var.agent.source_image_id == null ? [var.agent.image] : []

    content {
      publisher = source_image_reference.value.publisher
      offer     = source_image_reference.value.offer
      sku       = source_image_reference.value.sku
      version   = source_image_reference.value.version
    }
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Premium_LRS"
  }

  network_interface {
    name    = "nic-agent"
    primary = true

    ip_configuration {
      name      = "internal"
      primary   = true
      subnet_id = azurerm_subnet.agents.id
    }
  }

  identity {
    type         = "UserAssigned"
    identity_ids = each.value.identity_ids
  }

  boot_diagnostics {}

  lifecycle {
    # Jenkins scales the pools; Terraform sets only the starting size.
    ignore_changes = [instances]
  }

  depends_on = [azurerm_subnet_route_table_association.agents]
}
