resource "azurerm_resource_group" "this" {
  for_each = local.resource_groups

  name     = each.value.name
  location = each.value.location
  tags     = merge(var.tags, { purpose = each.value.purpose })
}

resource "azurerm_user_assigned_identity" "pipeline" {
  for_each = local.identities

  name                = each.value.name
  location            = each.value.location
  resource_group_name = azurerm_resource_group.this["ops-${each.value.location}"].name
  tags                = merge(var.tags, { pipeline-role = each.value.role })
}

module "ops_region" {
  source   = "../../modules/ops_region"
  for_each = local.regions

  name_prefix         = local.prefix
  zone                = local.zone
  location            = each.key
  region_code         = each.value.code
  resource_group_name = azurerm_resource_group.this["ops-${each.key}"].name
  state_account_id    = azurerm_storage_account.state.id

  blob_private_dns_zone_id = each.value.blob_private_dns_zone_id

  network = {
    address_space                 = each.value.address_space
    agents_subnet_cidr            = each.value.agents_subnet_cidr
    private_endpoints_subnet_cidr = each.value.private_endpoints_subnet_cidr
    dns_servers                   = each.value.dns_servers
    hub_vnet_id                   = each.value.hub_vnet_id
    use_remote_gateways           = each.value.use_remote_gateways
    egress_next_hop_ip            = each.value.egress_next_hop_ip
    operator_cidrs                = each.value.operator_cidrs
  }

  # Merge request jobs run on the plan pool, which holds no apply identity.
  pools = {
    plan = {
      instances    = var.agents.plan_instances
      identity_ids = [azurerm_user_assigned_identity.pipeline["plan-${each.key}"].id]
    }
    apply = {
      instances = var.agents.apply_instances
      identity_ids = [
        for role in local.pipeline_roles : azurerm_user_assigned_identity.pipeline["${role}-${each.key}"].id if role != "plan"
      ]
    }
  }

  agent = {
    sku                        = var.agents.sku
    admin_username             = var.agents.admin_username
    admin_ssh_public_key       = var.agents.admin_ssh_public_key
    zones                      = each.value.zones
    encryption_at_host_enabled = var.agents.encryption_at_host_enabled
    source_image_id            = var.agents.source_image_id
    terraform_version          = var.agents.terraform_version
  }

  tags = var.tags
}
