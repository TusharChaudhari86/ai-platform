variable "name" {
  description = "Key Vault name, from the naming module."
  type        = string
}

variable "location" {
  description = "Azure location."
  type        = string
}

variable "resource_group_name" {
  description = "Core resource group."
  type        = string
}

variable "tenant_id" {
  description = "Entra tenant ID."
  type        = string
}

variable "sku_name" {
  description = "standard, or premium when HSM-backed keys are required."
  type        = string
  default     = "standard"

  validation {
    condition     = contains(["standard", "premium"], var.sku_name)
    error_message = "sku_name must be standard or premium."
  }
}

variable "soft_delete_retention_days" {
  description = "Soft delete retention."
  type        = number
  default     = 90
}

variable "secret_readers" {
  description = "Principals granted Key Vault Secrets User, keyed by a stable name. Workload identities are granted by the cluster stack instead."
  type        = map(string)
  default     = {}
}

variable "private_endpoint" {
  description = "Subnet for the private endpoint and, optionally, the central private DNS zone ID."
  type = object({
    subnet_id   = string
    dns_zone_id = optional(string)
  })
}

variable "log_analytics_workspace_id" {
  description = "Workspace for diagnostic logs. Null skips diagnostics."
  type        = string
  default     = null
}

variable "tags" {
  description = "Tags on every resource."
  type        = map(string)
}
