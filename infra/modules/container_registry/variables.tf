variable "name" {
  description = "Resource name."
  type        = string
}

variable "resource_group_name" {
  description = "Resource group the resource lives in."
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

variable "sku" {
  description = "Premium supports private endpoints, IP rules and retention. Standard is always public."
  type        = string
  default     = "Premium"

  validation {
    condition     = contains(["Standard", "Premium"], var.sku)
    error_message = "sku must be Standard or Premium."
  }
}

variable "allowed_ips" {
  description = "Public IPs or ranges allowed to push and pull (Premium only). Empty means public access off."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for ip in var.allowed_ips : can(regex("^([0-9]{1,3}\\.){3}[0-9]{1,3}(/([0-9]|[12][0-9]|3[0-2]))?$", ip))])
    error_message = "allowed_ips must be IPv4 addresses or CIDR ranges."
  }

  validation {
    condition     = var.sku == "Premium" || length(var.allowed_ips) == 0
    error_message = "allowed_ips needs Premium; Standard cannot restrict network access."
  }
}

variable "pusher_principal_ids" {
  description = "Object IDs that may push and pull images (AcrPush)."
  type        = list(string)
  default     = []
}
