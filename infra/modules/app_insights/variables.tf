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

variable "workspace_id" {
  description = "Log Analytics workspace resource ID that stores the data."
  type        = string
}

variable "retention_days" {
  description = "Days App Insights keeps data."
  type        = number
  default     = 30

  validation {
    condition     = contains([30, 60, 90, 120, 180, 270, 365, 550, 730], var.retention_days)
    error_message = "retention_days must be one of 30, 60, 90, 120, 180, 270, 365, 550, 730."
  }
}

variable "public_ingestion_enabled" {
  description = "Accept telemetry over the public endpoint."
  type        = bool
  default     = false
}

variable "public_query_enabled" {
  description = "Allow queries from the public endpoint."
  type        = bool
  default     = false
}
