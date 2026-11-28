variable "names" {
  description = "Names from the naming module: spoke_vnet, aro_route, subnet_master, subnet_worker, subnet_private."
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
  description = "Spoke layout. ARO needs two empty subnets; private endpoints share a third."
  type = object({
    address_space                 = list(string)
    aro_master_subnet_cidr        = string
    aro_worker_subnet_cidr        = string
    private_endpoints_subnet_cidr = string
    dns_servers                   = optional(list(string), [])
    hub_vnet_id                   = optional(string)
    use_remote_gateways           = optional(bool, false)
    egress_next_hop_ip            = string
  })

  validation {
    condition = alltrue([
      for cidr in concat(var.network.address_space, [var.network.aro_master_subnet_cidr, var.network.aro_worker_subnet_cidr, var.network.private_endpoints_subnet_cidr]) :
      can(cidrhost(cidr, 0))
    ])
    error_message = "Every address range must be valid CIDR notation."
  }

  validation {
    condition     = tonumber(split("/", var.network.aro_master_subnet_cidr)[1]) <= 27 && tonumber(split("/", var.network.aro_worker_subnet_cidr)[1]) <= 27
    error_message = "ARO subnets must be /27 or larger."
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
