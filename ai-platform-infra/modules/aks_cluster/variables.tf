variable "name" {
  description = "Cluster name, from the naming module."
  type        = string
}

variable "location" {
  description = "Azure location."
  type        = string
}

variable "resource_group_name" {
  description = "Cluster resource group created by bootstrap. The kubelet identity lives here too."
  type        = string
}

variable "cluster" {
  description = "Cluster profile. CIDRs, FIPS and the private DNS zone are fixed at creation."
  type = object({
    kubernetes_version         = string
    sku_tier                   = optional(string, "Standard")
    node_resource_group_name   = string
    pod_cidr                   = optional(string, "10.244.0.0/16")
    service_cidr               = optional(string, "172.16.0.0/16")
    dns_service_ip             = optional(string, "172.16.0.10")
    fips_enabled               = optional(bool, true)
    private_dns_zone_id        = string
    admin_group_object_ids     = list(string)
    automatic_upgrade_channel  = optional(string, "patch")
    node_os_upgrade_channel    = optional(string, "NodeImage")
    log_analytics_workspace_id = optional(string)
  })

  validation {
    condition     = can(regex("^[0-9]+\\.[0-9]+(\\.[0-9]+)?$", var.cluster.kubernetes_version))
    error_message = "kubernetes_version must look like 1.33 or 1.33.2."
  }

  # Azure Linux 3.0 (and FIPS on Azure Linux) needs Kubernetes 1.32 or later;
  # Azure Linux 2.0 images were removed on 2026-10-31.
  validation {
    condition = can(regex("^[0-9]+\\.[0-9]+", var.cluster.kubernetes_version)) && (
      tonumber(split(".", var.cluster.kubernetes_version)[0]) > 1 ||
      tonumber(split(".", var.cluster.kubernetes_version)[1]) >= 32
    )
    error_message = "kubernetes_version must be 1.32 or later (Azure Linux 3.0 with FIPS)."
  }

  validation {
    condition     = contains(["Standard", "Premium"], var.cluster.sku_tier)
    error_message = "sku_tier must be Standard or Premium: Free has no uptime SLA."
  }

  # Central zone owned by the network team (plan §9.1: never a duplicate zone);
  # "System" is accepted only for a sandbox without the hub.
  validation {
    condition     = var.cluster.private_dns_zone_id == "System" || can(regex("(?i)/providers/Microsoft\\.Network/privateDnsZones/privatelink\\.[a-z0-9]+\\.azmk8s\\.io$", var.cluster.private_dns_zone_id))
    error_message = "private_dns_zone_id must be the central privatelink.<region>.azmk8s.io zone ID, or System for a sandbox."
  }

  validation {
    condition     = length(var.cluster.admin_group_object_ids) > 0
    error_message = "Name at least one Entra admin group: local accounts are disabled."
  }

  # "none" turns automatic upgrades off; main.tf sends it to the provider as unset,
  # because "none" is not a provider value.
  validation {
    condition = (
      contains(["patch", "stable", "rapid", "node-image", "none"], var.cluster.automatic_upgrade_channel) &&
      contains(["NodeImage", "SecurityPatch", "Unmanaged", "None"], var.cluster.node_os_upgrade_channel)
    )
    error_message = "automatic_upgrade_channel must be patch, stable, rapid, node-image or none; node_os_upgrade_channel NodeImage, SecurityPatch, Unmanaged or None."
  }

  validation {
    condition     = var.cluster.automatic_upgrade_channel != "node-image" || var.cluster.node_os_upgrade_channel == "NodeImage"
    error_message = "The node-image cluster channel requires node_os_upgrade_channel = NodeImage."
  }
}

variable "control_plane_identity" {
  description = "User-assigned identity the landing stack created, already holding Network Contributor on the node subnets and route table, and Private DNS Zone Contributor on the zone."
  type = object({
    id           = string
    principal_id = string
  })
}

variable "network" {
  description = "Node subnets from the landing stack."
  type = object({
    system_subnet_id = string
    user_subnet_id   = string
  })
}

variable "registry_id" {
  description = "Container registry the kubelet pulls from (AcrPull)."
  type        = string
}

variable "nodes" {
  description = "Node pools. The autoscaler owns node counts between min and max; three zones where the region has them."
  type = object({
    zones                   = optional(list(string), ["1", "2", "3"])
    system_vm_size          = optional(string, "Standard_D4s_v5")
    system_min_count        = optional(number, 3)
    system_max_count        = optional(number, 5)
    user_vm_size            = optional(string, "Standard_D4s_v5")
    user_min_count          = optional(number, 3)
    user_max_count          = optional(number, 10)
    os_disk_size_gb         = optional(number, 128)
    host_encryption_enabled = optional(bool, true)
  })
  default = {}

  validation {
    condition     = var.nodes.system_min_count >= 3 && var.nodes.user_min_count >= 3
    error_message = "Keep at least three nodes per pool, so a zone or node loss leaves the gateway's three replicas schedulable."
  }

  validation {
    condition     = var.nodes.system_max_count >= var.nodes.system_min_count && var.nodes.user_max_count >= var.nodes.user_min_count
    error_message = "max_count must be at least min_count."
  }
}

variable "tags" {
  description = "Tags on every resource."
  type        = map(string)
}
