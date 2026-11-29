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

# --- Stage 4 only; values in env/<env>/04-registry.tfvars ---

variable "registry_sku" {
  description = "Premium supports private endpoints, IP rules and retention. Standard is always public."
  type        = string
  default     = "Premium"

  validation {
    condition     = contains(["Standard", "Premium"], var.registry_sku)
    error_message = "registry_sku must be Standard or Premium."
  }
}

variable "registry_allowed_ips" {
  description = "Public IPs or ranges allowed to push and pull (Premium only). Empty means public access off."
  type        = list(string)
  default     = []

  validation {
    condition = alltrue([
      for ip in var.registry_allowed_ips :
      can(regex("^([0-9]{1,3}\\.){3}[0-9]{1,3}(/([0-9]|[12][0-9]|3[0-2]))?$", ip))
    ])
    error_message = "registry_allowed_ips must be IPv4 addresses or CIDR ranges."
  }

  validation {
    condition     = var.registry_sku == "Premium" || length(var.registry_allowed_ips) == 0
    error_message = "registry_allowed_ips needs Premium; Standard cannot restrict network access."
  }
}
