variable "name" {
  description = "Virtual network name."
  type        = string
}

variable "resource_group_name" {
  description = "Resource group the network lives in."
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

variable "address_space" {
  description = "VNet range in CIDR notation; must be a private (RFC 1918) range."
  type        = string

  validation {
    condition     = can(cidrnetmask(var.address_space)) && can(regex("^(10\\.|172\\.(1[6-9]|2[0-9]|3[01])\\.|192\\.168\\.)", var.address_space))
    error_message = "address_space must be a private (RFC 1918) CIDR range, for example 10.20.0.0/22."
  }
}

variable "subnets" {
  description = <<-EOT
    Subnets by key. Each gets its own NSG with Azure's default rules plus inbound_rules.
    service_endpoints lets the subnet reach those services over the Azure backbone,
    so each service's firewall can admit the subnet.
  EOT
  type = map(object({
    name                              = string
    address_prefix                    = string
    nsg_name                          = string
    service_endpoints                 = optional(list(string), [])
    private_endpoint_network_policies = optional(string, "Disabled")
    inbound_rules = optional(map(object({
      priority = number
      port     = string
      source   = string
    })), {})
  }))
}

variable "route_table" {
  description = "Optional: send the listed subnets' outbound traffic to a firewall. null means no route table."
  type = object({
    name                = string
    firewall_private_ip = string
    subnet_keys         = list(string)
  })
  default = null

  validation {
    condition     = var.route_table == null || can(regex("^([0-9]{1,3}\\.){3}[0-9]{1,3}$", try(var.route_table.firewall_private_ip, "")))
    error_message = "route_table.firewall_private_ip must be an IPv4 address."
  }
}
