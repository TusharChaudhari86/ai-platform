variable "zone" {
  description = "nonprod or prod."
  type        = string
}

variable "location" {
  description = "Azure location of this regional apply."
  type        = string
}

variable "unique_suffix" {
  description = "Suffix for globally unique names."
  type        = string
}

variable "environments" {
  description = "Environments hosted on this cluster: dev and uat in nonprod, prod in prod. Each gets its own namespace and identities."
  type        = list(string)

  validation {
    condition     = length(var.environments) > 0 && alltrue([for e in var.environments : contains(["dev", "uat", "prod"], e)])
    error_message = "environments must list dev, uat or prod."
  }
}

variable "cluster" {
  description = "Cluster profile; see modules/aks_cluster. The node resource group name is derived."
  type = object({
    kubernetes_version         = string
    sku_tier                   = optional(string, "Standard")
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
}

variable "nodes" {
  description = "Node pools; see modules/aks_cluster."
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
}

variable "registry_primary_location" {
  description = "Region whose landing stack created the zone's container registry."
  type        = string
}

variable "tags" {
  description = "Tags on every resource."
  type        = map(string)
}
