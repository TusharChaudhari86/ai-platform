variable "names" {
  description = "Names from the naming module: spoke_vnet, aks_route, subnet_system, subnet_user, subnet_private."
  type        = map(string)
}

variable "location" {
  description = "Azure location."
  type        = string
}

variable "resource_group_name" {
  description = "Landing resource group created by bootstrap."
  type        = string
}

variable "network" {
  description = "Spoke layout. AKS uses Azure CNI Overlay, so node subnets hold node IPs only (pods get overlay addresses); the user subnet also holds the ingress controller's internal load balancer IP."
  type = object({
    address_space                 = list(string)
    aks_system_subnet_cidr        = string
    aks_user_subnet_cidr          = string
    private_endpoints_subnet_cidr = string
    dns_servers                   = optional(list(string), [])
    hub_vnet_id                   = optional(string)
    use_remote_gateways           = optional(bool, false)
    egress_next_hop_ip            = string
  })

  validation {
    condition = alltrue([
      for cidr in concat(var.network.address_space, [var.network.aks_system_subnet_cidr, var.network.aks_user_subnet_cidr, var.network.private_endpoints_subnet_cidr]) :
      can(cidrhost(cidr, 0))
    ])
    error_message = "Every address range must be valid CIDR notation."
  }

  validation {
    condition     = tonumber(split("/", var.network.aks_system_subnet_cidr)[1]) <= 27 && tonumber(split("/", var.network.aks_user_subnet_cidr)[1]) <= 26
    error_message = "AKS system subnet must be /27 or larger, user subnet /26 or larger (autoscaling, surge nodes, ingress IP)."
  }

  validation {
    condition     = can(cidrhost("${var.network.egress_next_hop_ip}/32", 0))
    error_message = "egress_next_hop_ip must be an IPv4 address."
  }
}

variable "tags" {
  description = "Tags on every resource."
  type        = map(string)
}
