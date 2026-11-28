variable "name" {
  description = "Cluster name, from the naming module."
  type        = string
}

variable "location" {
  description = "Azure location."
  type        = string
}

variable "resource_group_name" {
  description = "Cluster resource group created by bootstrap. Operator identities live here too."
  type        = string
}

variable "cluster" {
  description = "Cluster profile. Domain, version, FIPS and CIDRs are fixed at creation."
  type = object({
    domain                      = string
    version                     = string
    fips_enabled                = optional(bool, true)
    managed_resource_group_name = string
    pod_cidr                    = optional(string, "10.128.0.0/14")
    service_cidr                = optional(string, "172.30.0.0/16")
  })

  validation {
    condition     = can(regex("^[0-9]+\\.[0-9]+\\.[0-9]+$", var.cluster.version))
    error_message = "version must be an exact OpenShift version such as 4.19.20."
  }

  validation {
    condition     = can(regex("^[a-z0-9]([a-z0-9.-]*[a-z0-9])?$", var.cluster.domain))
    error_message = "domain must be lowercase DNS characters."
  }
}

variable "pull_secret" {
  description = "Red Hat pull secret. Stored in state; state is confidential (plan §9.3). Null skips Red Hat content."
  type        = string
  default     = null
  sensitive   = true
}

variable "network" {
  description = "Spoke network created by the landing stack."
  type = object({
    vnet_id          = string
    master_subnet_id = string
    worker_subnet_id = string
    route_table_id   = string
  })
}

variable "nodes" {
  description = "Node sizes and the starting worker count. Worker scaling afterwards belongs to GitOps machine sets."
  type = object({
    master_vm_size             = optional(string, "Standard_D8s_v5")
    worker_vm_size             = optional(string, "Standard_D4s_v5")
    worker_disk_size_gb        = optional(number, 128)
    worker_count               = optional(number, 3)
    encryption_at_host_enabled = optional(bool, true)
  })
  default = {}

  validation {
    condition     = var.nodes.worker_count >= 3
    error_message = "ARO needs at least three workers."
  }
}

variable "resource_provider_object_id" {
  description = "Object ID of the Azure Red Hat OpenShift resource provider service principal in the tenant (M0 input)."
  type        = string
}

variable "tags" {
  description = "Tags on every resource."
  type        = map(string)
}
