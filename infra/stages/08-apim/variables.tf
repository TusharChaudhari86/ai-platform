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

# --- Stage 8 only; values in env/<env>/08-apim.tfvars ---

variable "apim_sku_name" {
  description = "Tier and units. Developer_1 is the cheapest that can sit in a VNet (no SLA); Premium_N for production."
  type        = string
  default     = "Premium_1"

  validation {
    condition     = can(regex("^(Developer_1|Premium_[1-9][0-9]?)$", var.apim_sku_name))
    error_message = "apim_sku_name must be Developer_1 or Premium_<units>; other tiers cannot be placed in a VNet this way."
  }
}

variable "apim_virtual_network_type" {
  description = "External: gateway reachable from the internet, backends reached through the VNet. Internal: gateway reachable only from the VNet."
  type        = string
  default     = "Internal"

  validation {
    condition     = contains(["External", "Internal"], var.apim_virtual_network_type)
    error_message = "apim_virtual_network_type must be External or Internal."
  }
}

variable "publisher_name" {
  description = "Organisation name shown by APIM."
  type        = string
}

variable "publisher_email" {
  description = "Address APIM sends system notifications to. Use a team mailbox, not a personal one."
  type        = string

  validation {
    condition     = can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", var.publisher_email))
    error_message = "publisher_email must be an email address."
  }
}
