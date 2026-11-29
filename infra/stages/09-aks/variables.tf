# --- Common: every stage declares these; values in env/<env>/common.tfvars ---

variable "subscription_id" {
  description = "Subscription for this zone's resources."
  type        = string

  validation {
    condition     = can(regex("^[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}$", var.subscription_id))
    error_message = "subscription_id must be a lowercase GUID."
  }
}

variable "tenant_id" {
  description = "Entra tenant ID."
  type        = string

  validation {
    condition     = can(regex("^[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}$", var.tenant_id))
    error_message = "tenant_id must be a lowercase GUID."
  }
}

variable "environment" {
  description = "dev, uat or prod."
  type        = string
}

variable "location" {
  description = "Azure location."
  type        = string
}

variable "unique_suffix" {
  description = "2 to 6 character organisation code for globally unique names."
  type        = string
}

variable "tags" {
  description = "Required tags except env, which is added from environment."
  type        = map(string)

  validation {
    condition     = alltrue([for key in ["owner", "data-class", "cost-centre"] : contains(keys(var.tags), key) && trimspace(lookup(var.tags, key, "")) != ""])
    error_message = "tags must set owner, data-class and cost-centre."
  }
}

# --- Stage 9 only; values in env/<env>/09-aks.tfvars ---

variable "kubernetes_version" {
  description = "Kubernetes minor version, for example 1.36. Patches are applied automatically."
  type        = string

  validation {
    condition     = can(regex("^1\\.(3[2-9]|[4-9][0-9])$", var.kubernetes_version))
    error_message = "kubernetes_version must be a minor version of 1.32 or later, such as 1.36."
  }
}

variable "aks_sku_tier" {
  description = "Free has no control-plane SLA and costs nothing; Standard adds the SLA."
  type        = string
  default     = "Standard"

  validation {
    condition     = contains(["Free", "Standard", "Premium"], var.aks_sku_tier)
    error_message = "aks_sku_tier must be Free, Standard or Premium."
  }
}

variable "system_node_pool" {
  description = "System pool: runs cluster add-ons, and workloads too when there is no user pool."
  type = object({
    vm_size         = string
    min_count       = number
    max_count       = number
    os_disk_size_gb = number
  })
  default = {
    vm_size         = "Standard_D2as_v5"
    min_count       = 2
    max_count       = 3
    os_disk_size_gb = 128
  }

  validation {
    condition     = var.system_node_pool.min_count >= 1 && var.system_node_pool.max_count >= var.system_node_pool.min_count && var.system_node_pool.os_disk_size_gb >= 30
    error_message = "system_node_pool needs min_count of at least 1, max_count not below min_count, and an OS disk of at least 30 GB."
  }
}

variable "user_node_pool" {
  description = "Separate pool for workloads. null runs workloads on the system pool, which saves a node."
  type = object({
    vm_size         = string
    min_count       = number
    max_count       = number
    os_disk_size_gb = number
  })
  default = {
    vm_size         = "Standard_D2as_v5"
    min_count       = 2
    max_count       = 5
    os_disk_size_gb = 128
  }

  validation {
    condition     = var.user_node_pool == null || try(var.user_node_pool.min_count >= 0 && var.user_node_pool.max_count >= var.user_node_pool.min_count && var.user_node_pool.max_count >= 1, false)
    error_message = "user_node_pool needs max_count of at least 1 and not below min_count."
  }
}

variable "aks_outbound_type" {
  description = "loadBalancer without a hub firewall; userDefinedRouting when stage 2 routes egress to a firewall. Must match stage 2's aks_outbound_type output."
  type        = string
  default     = "loadBalancer"

  validation {
    condition     = contains(["loadBalancer", "userDefinedRouting"], var.aks_outbound_type)
    error_message = "aks_outbound_type must be loadBalancer or userDefinedRouting."
  }
}

variable "run_command_enabled" {
  description = "Allow `az aks command invoke`, the way to run kubectl against the private API server without a VPN or jump host."
  type        = bool
  default     = false
}

variable "container_insights_enabled" {
  description = "Send container logs and metrics to the stage 3 workspace."
  type        = bool
  default     = true
}
