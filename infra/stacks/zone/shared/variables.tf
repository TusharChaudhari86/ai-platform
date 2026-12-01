# Values in environments/<zone>/shared.tfvars.

variable "log_retention_days" {
  description = "Days the workspace keeps data."
  type        = number
  default     = 30
}

variable "log_daily_quota_gb" {
  description = "Daily ingestion cap in GB, a cost guard. null means no cap."
  type        = number
  default     = null
}

variable "log_public_ingestion_enabled" {
  description = "Accept telemetry over the public endpoint. Needed until an Azure Monitor private link scope exists."
  type        = bool
  default     = false
}

variable "log_public_query_enabled" {
  description = "Allow queries from the public endpoint, for example the portal from a laptop."
  type        = bool
  default     = false
}

variable "registry_sku" {
  description = "Premium supports private endpoints, IP rules and retention; with Premium, only operator_ips may reach it. Standard is always public."
  type        = string
  default     = "Premium"
}

variable "alert_email" {
  description = "Mailbox for alerts and budget warnings."
  type        = string
}

variable "monthly_budget" {
  description = "Monthly cost budget for the subscription, in its billing currency."
  type        = number
}

variable "budget_start_date" {
  description = "First day of the first budget month, YYYY-MM-01."
  type        = string
}

variable "diagnostic_log_categories" {
  description = "Log categories sent to the workspace, for the registry and the state account's blobs."
  type = object({
    registry    = list(string)
    state_blobs = list(string)
  })
  default = {
    registry    = ["ContainerRegistryLoginEvents", "ContainerRegistryRepositoryEvents"]
    state_blobs = ["StorageWrite", "StorageDelete"]
  }
}
