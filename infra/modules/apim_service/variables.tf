variable "name" {
  description = "API Management instance name; globally unique."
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

variable "public_ip_name" {
  description = "Name of the Standard public IP APIM needs when placed in a VNet."
  type        = string
}

variable "subnet_id" {
  description = "Subnet APIM is placed in."
  type        = string
}

variable "sku_name" {
  description = "Tier and units. Developer_1 is the cheapest that can sit in a VNet (no SLA); Premium_N for production."
  type        = string
  default     = "Premium_1"

  validation {
    condition     = can(regex("^(Developer_1|Premium_[1-9][0-9]?)$", var.sku_name))
    error_message = "sku_name must be Developer_1 or Premium_<units>; other tiers cannot be placed in a VNet this way."
  }
}

variable "virtual_network_type" {
  description = "External: gateway reachable from the internet, backends reached through the VNet. Internal: gateway reachable only from the VNet."
  type        = string
  default     = "Internal"

  validation {
    condition     = contains(["External", "Internal"], var.virtual_network_type)
    error_message = "virtual_network_type must be External or Internal."
  }
}

variable "publisher_name" {
  description = "Organisation name shown by APIM."
  type        = string
}

variable "publisher_email" {
  description = "Address APIM sends system notifications to."
  type        = string

  validation {
    condition     = can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", var.publisher_email))
    error_message = "publisher_email must be an email address."
  }
}

variable "token_exchange_identity_name" {
  description = "Name of the user-assigned identity APIM signs token exchanges with (federated credential on the platform API)."
  type        = string
}
