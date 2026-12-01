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

variable "retention_days" {
  description = "Days the workspace keeps data. 30 is the minimum."
  type        = number
  default     = 30

  validation {
    condition     = var.retention_days >= 30 && var.retention_days <= 730
    error_message = "retention_days must be from 30 to 730."
  }
}

variable "daily_quota_gb" {
  description = "Daily ingestion cap in GB, a cost guard. null means no cap."
  type        = number
  default     = null

  validation {
    condition     = var.daily_quota_gb == null || try(var.daily_quota_gb > 0, false)
    error_message = "daily_quota_gb must be greater than 0, or null for no cap."
  }
}

variable "public_ingestion_enabled" {
  description = "Accept telemetry over the public endpoint. Needed until an Azure Monitor private link scope exists."
  type        = bool
  default     = false
}

variable "public_query_enabled" {
  description = "Allow queries from the public endpoint, for example the portal from a laptop."
  type        = bool
  default     = false
}
