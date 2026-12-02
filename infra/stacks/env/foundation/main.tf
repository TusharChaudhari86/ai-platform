# The environment's resource group, network and Application Insights.
module "naming" {
  source          = "../../../modules/naming"
  zone            = var.zone
  environment     = var.environment
  location        = var.location
  subscription_id = var.subscription_id
  unique_token    = var.unique_token
}

locals {
  names    = module.naming.env
  zone_ids = module.naming.ids.zone
  tags     = merge(var.tags, { env = var.environment })
}

locals {
  # Four equal quarters of the VNet range, one per possible subnet; only the
  # subnets in var.subnets are created.
  subnet_index = {
    aks_system        = 0
    aks_user          = 1
    private_endpoints = 2
    apim              = 3
  }

  # Service endpoints (free): traffic from these subnets to the listed services
  # stays on the Azure backbone, and each service's firewall admits the subnet.
  # AKS (mcp-gateway): Key Vault secrets, Event Hubs audit, outbox storage.
  # APIM: Event Hubs logger, Azure OpenAI.
  service_endpoints = {
    # CognitiveServices: mcp-gateway calls Azure OpenAI (plan D26).
    aks_system        = ["Microsoft.KeyVault", "Microsoft.EventHub", "Microsoft.Storage", "Microsoft.CognitiveServices"]
    aks_user          = ["Microsoft.KeyVault", "Microsoft.EventHub", "Microsoft.Storage", "Microsoft.CognitiveServices"]
    private_endpoints = []
    apim              = ["Microsoft.EventHub", "Microsoft.CognitiveServices"]
  }

  # Inbound rules APIM needs in a VNet. Outbound needs (Storage, SQL, Key Vault,
  # Azure Monitor) are covered by the default AllowInternetOutBound rule.
  apim_inbound_rules = {
    client-https  = { priority = 100, port = "443", source = "Internet" }
    management    = { priority = 110, port = "3443", source = "ApiManagement" }
    load-balancer = { priority = 120, port = "6390", source = "AzureLoadBalancer" }
  }
}

resource "azurerm_resource_group" "env" {
  name     = local.names.resource_group
  location = var.location
  tags     = local.tags
}

module "network" {
  source = "../../../modules/network"

  name                = local.names.vnet
  resource_group_name = azurerm_resource_group.env.name
  location            = var.location
  tags                = local.tags
  address_space       = var.vnet_address_space

  subnets = {
    for key, index in local.subnet_index : key => {
      name                              = local.names.subnets[key]
      address_prefix                    = cidrsubnet(var.vnet_address_space, 2, index)
      nsg_name                          = local.names.nsgs[key]
      service_endpoints                 = local.service_endpoints[key]
      private_endpoint_network_policies = key == "private_endpoints" ? "Enabled" : "Disabled"
      inbound_rules                     = key == "apim" ? local.apim_inbound_rules : {}
    } if contains(var.subnets, key)
  }

  route_table = var.firewall_private_ip == null ? null : {
    name                = local.names.route_table
    firewall_private_ip = var.firewall_private_ip
    subnet_keys         = [for key in ["aks_system", "aks_user"] : key if contains(var.subnets, key)]
  }
}

module "app_insights" {
  source = "../../../modules/app_insights"

  name                     = local.names.app_insights
  resource_group_name      = azurerm_resource_group.env.name
  location                 = var.location
  tags                     = local.tags
  workspace_id             = local.zone_ids.log_analytics
  retention_days           = var.app_insights_retention_days
  public_ingestion_enabled = var.app_insights_public_ingestion_enabled
  public_query_enabled     = var.app_insights_public_query_enabled
}
