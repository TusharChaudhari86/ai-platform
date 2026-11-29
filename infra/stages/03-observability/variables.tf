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

# --- Stage 3 only; values in env/<env>/03-observability.tfvars ---

variable "log_retention_days" {
  description = "Days the workspace and App Insights keep data. 30 is the minimum."
  type        = number
  default     = 30

  # App Insights accepts only these values; the workspace accepts any from 30 to 730.
  validation {
    condition     = contains([30, 60, 90, 120, 180, 270, 365, 550, 730], var.log_retention_days)
    error_message = "log_retention_days must be one of 30, 60, 90, 120, 180, 270, 365, 550, 730."
  }
}

variable "log_daily_quota_gb" {
  description = "Daily ingestion cap in GB, a cost guard for non-production. null means no cap. Audit evidence does not go here, so a cap cannot drop it."
  type        = number
  default     = null

  validation {
    condition     = var.log_daily_quota_gb == null || try(var.log_daily_quota_gb > 0, false)
    error_message = "log_daily_quota_gb must be greater than 0, or null for no cap."
  }
}

variable "public_ingestion_enabled" {
  description = "Accept telemetry over the public endpoint. Off by default; needed until an Azure Monitor private link scope exists. Diagnostic settings work either way."
  type        = bool
  default     = false
}

variable "public_query_enabled" {
  description = "Allow queries from the public endpoint, for example the portal from a laptop. Off by default."
  type        = bool
  default     = false
}
