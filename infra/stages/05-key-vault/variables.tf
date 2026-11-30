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

# --- Stage 5 only; values in env/<env>/05-key-vault.tfvars ---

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

variable "key_vault_allowed_ips" {
  description = "Public IPs or ranges allowed to reach the vault, for example your laptop. Empty means public access off."
  type        = list(string)
  default     = []

  validation {
    condition = alltrue([
      for ip in var.key_vault_allowed_ips :
      can(regex("^([0-9]{1,3}\\.){3}[0-9]{1,3}(/([0-9]|[12][0-9]|3[0-2]))?$", ip))
    ])
    error_message = "key_vault_allowed_ips must be IPv4 addresses or CIDR ranges."
  }
}

variable "key_vault_allowed_subnets" {
  description = "Stage 2 subnet keys admitted through their Microsoft.KeyVault service endpoint, for example aks_system."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for k in var.key_vault_allowed_subnets : contains(["aks_system", "aks_user", "apim"], k)])
    error_message = "key_vault_allowed_subnets entries must be aks_system, aks_user or apim."
  }
}
