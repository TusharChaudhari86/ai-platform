variable "name" {
  description = "AKS cluster name; also its DNS prefix."
  type        = string
}

variable "resource_group_name" {
  description = "Resource group the resources live in."
  type        = string
}

variable "location" {
  description = "Azure location."
  type        = string
}

variable "tags" {
  description = "Tags for every resource."
  type        = map(string)
  default     = {}
}

variable "tenant_id" {
  description = "Entra tenant used for cluster sign-in."
  type        = string
}

variable "node_resource_group" {
  description = "Name of the resource group AKS creates for node resources."
  type        = string
}

variable "control_plane_identity_name" {
  description = "Name of the user-assigned identity the control plane runs as."
  type        = string
}

variable "kubelet_identity_name" {
  description = "Name of the user-assigned identity nodes use to pull images."
  type        = string
}

variable "vnet_id" {
  description = "VNet the cluster's nodes live in; the control plane manages load balancers there."
  type        = string
}

variable "system_subnet_id" {
  description = "Subnet for the system node pool."
  type        = string
}

variable "user_subnet_id" {
  description = "Subnet for the user node pool. Required when user_node_pool is set."
  type        = string
  default     = null

  validation {
    condition     = var.user_node_pool == null || var.user_subnet_id != null
    error_message = "A user node pool needs user_subnet_id (the aks_user subnet)."
  }
}

variable "registry_id" {
  description = "Container registry nodes may pull from (AcrPull for the kubelet identity). null: no registry role; images come from elsewhere with a pull secret."
  type        = string
  default     = null
}

variable "log_analytics_workspace_id" {
  description = "Workspace for Container Insights. null turns Container Insights off."
  type        = string
  default     = null
}

variable "cluster_admin_principal_ids" {
  description = "Object IDs that administer the cluster through Entra (Azure Kubernetes Service RBAC Cluster Admin)."
  type        = list(string)
  default     = []
}

variable "kubernetes_version" {
  description = "Kubernetes minor version, for example 1.36. Patches are applied automatically."
  type        = string

  validation {
    condition     = can(regex("^1\\.(3[2-9]|[4-9][0-9])$", var.kubernetes_version))
    error_message = "kubernetes_version must be a minor version of 1.32 or later, such as 1.36."
  }
}

variable "sku_tier" {
  description = "Free has no control-plane SLA and costs nothing; Standard adds the SLA."
  type        = string
  default     = "Standard"

  validation {
    condition     = contains(["Free", "Standard", "Premium"], var.sku_tier)
    error_message = "sku_tier must be Free, Standard or Premium."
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

variable "outbound_type" {
  description = "loadBalancer without a hub firewall; userDefinedRouting when the subnets route egress to a firewall."
  type        = string
  default     = "loadBalancer"

  validation {
    condition     = contains(["loadBalancer", "userDefinedRouting"], var.outbound_type)
    error_message = "outbound_type must be loadBalancer or userDefinedRouting."
  }
}

variable "private_cluster_enabled" {
  description = "API server only on a private endpoint. false exposes it publicly, limited to authorized_ip_ranges. Changing it replaces the cluster."
  type        = bool
  default     = true
}

variable "authorized_ip_ranges" {
  description = "CIDRs allowed to reach a public API server. Ignored for a private cluster."
  type        = list(string)
  default     = []

  validation {
    condition     = var.private_cluster_enabled || length(var.authorized_ip_ranges) > 0
    error_message = "A public API server needs at least one authorized_ip_ranges entry."
  }

  validation {
    condition     = alltrue([for cidr in var.authorized_ip_ranges : can(cidrhost(cidr, 0))])
    error_message = "authorized_ip_ranges must be CIDRs, such as 203.0.113.7/32."
  }
}

variable "run_command_enabled" {
  description = "Allow `az aks command invoke`, the way to run kubectl against the private API server without a VPN or jump host."
  type        = bool
  default     = false
}

variable "pod_cidr" {
  description = "Overlay range for pods. Must not overlap the VNet or anything peered with it."
  type        = string
  default     = "192.168.0.0/16"
}

variable "service_cidr" {
  description = "Range for Kubernetes services. Must not overlap the VNet or anything peered with it."
  type        = string
  default     = "172.16.0.0/16"
}
