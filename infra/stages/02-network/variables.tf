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

# --- Stage 2 only; values in env/<env>/02-network.tfvars ---

variable "vnet_address_space" {
  description = "VNet range, /16 to /22. Split into four equal subnets: AKS system, AKS user, private endpoints, one spare."
  type        = string

  validation {
    condition = (
      can(cidrnetmask(var.vnet_address_space)) &&
      tonumber(try(split("/", var.vnet_address_space)[1], 0)) >= 16 &&
      tonumber(try(split("/", var.vnet_address_space)[1], 0)) <= 22 &&
      can(regex("^(10\\.|172\\.(1[6-9]|2[0-9]|3[01])\\.|192\\.168\\.)", var.vnet_address_space))
    )
    error_message = "vnet_address_space must be a private (RFC 1918) range from /16 to /22, for example 10.20.0.0/22."
  }
}

variable "firewall_private_ip" {
  description = "Private IP of a hub firewall. When set, AKS subnets send all outbound traffic to it. When null, AKS uses its own load balancer for egress."
  type        = string
  default     = null

  validation {
    condition     = var.firewall_private_ip == null || can(regex("^([0-9]{1,3}\\.){3}[0-9]{1,3}$", var.firewall_private_ip))
    error_message = "firewall_private_ip must be an IPv4 address or null."
  }
}
