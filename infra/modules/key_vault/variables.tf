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

variable "tenant_id" {
  description = "Entra tenant that authenticates requests to the vault."
  type        = string
}

variable "soft_delete_retention_days" {
  description = "Days a deleted vault and its secrets can be recovered."
  type        = number
  default     = 90

  validation {
    condition     = var.soft_delete_retention_days >= 7 && var.soft_delete_retention_days <= 90
    error_message = "soft_delete_retention_days must be from 7 to 90."
  }
}

variable "purge_protection_enabled" {
  description = "Block permanent deletion until the retention period ends. Cannot be turned off once on."
  type        = bool
  default     = true
}

variable "allowed_ips" {
  description = "Public IPs or ranges allowed to reach the vault. With no IPs and no subnets, public access is off."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for ip in var.allowed_ips : can(regex("^([0-9]{1,3}\\.){3}[0-9]{1,3}(/([0-9]|[12][0-9]|3[0-2]))?$", ip))])
    error_message = "allowed_ips must be IPv4 addresses or CIDR ranges."
  }
}

variable "allowed_subnet_ids" {
  description = "Subnets admitted through their Microsoft.KeyVault service endpoint."
  type        = list(string)
  default     = []
}

variable "secrets_officer_principal_ids" {
  description = "Object IDs that may add, read and delete secrets (Key Vault Secrets Officer)."
  type        = list(string)
  default     = []
}
