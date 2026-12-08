# Values in environments/<env>/data.tfvars.

variable "operator_access_enabled" {
  description = "Let operators (operator_object_ids from operator_ips) manage Key Vault secrets, call the models directly and read the audit hubs, for testing from a laptop. Off for production."
  type        = bool
  default     = false
}

# --- Key Vault ---

variable "key_vault_soft_delete_retention_days" {
  description = "Days a deleted vault and its secrets can be recovered."
  type        = number
  default     = 90
}

variable "key_vault_purge_protection_enabled" {
  description = "Block permanent deletion until the retention period ends. Cannot be turned off once on."
  type        = bool
  default     = true
}

# --- Audit: Event Hubs and evidence storage ---

variable "event_hubs_sku" {
  description = "Standard or Premium (plan D11)."
  type        = string
  default     = "Standard"
}

variable "event_hubs_capacity" {
  description = "Throughput units (Standard) or processing units (Premium)."
  type        = number
  default     = 1
}

variable "event_hub_retention_days" {
  description = "Days events stay in each hub."
  type        = number
  default     = 7
}

variable "capture_enabled" {
  description = "Event Hubs Capture copies every event into the evidence container. Costs about USD 0.10 an hour on Standard."
  type        = bool
  default     = true
}

variable "evidence_replication" {
  description = "Replication of the evidence storage account."
  type        = string
  default     = "ZRS"
}

variable "evidence_retention_days" {
  description = "Days blobs in the evidence container cannot be changed or deleted."
  type        = number
  default     = 365
}

variable "evidence_policy_locked" {
  description = "Lock the immutability policy; a locked policy can never be shortened or removed."
  type        = bool
  default     = true
}

# --- Models ---

variable "model_deployments" {
  description = "Model deployments by deployment name. capacity is in thousands of tokens per minute."
  type = map(object({
    model_name    = string
    model_version = string
    sku_name      = string
    capacity      = number
  }))
  default = {}
}

# --- Monitoring ---

variable "diagnostic_log_categories" {
  description = "Log categories sent to the zone workspace, per resource of this stack."
  type = object({
    key_vault      = list(string)
    event_hubs     = list(string)
    openai         = list(string)
    evidence_blobs = list(string)
  })
  default = {
    key_vault      = ["AuditEvent"]
    event_hubs     = ["OperationalLogs"]
    openai         = ["Audit", "RequestResponse"]
    evidence_blobs = ["StorageWrite", "StorageDelete"]
  }
}

variable "alerts_enabled" {
  description = "Create this stack's metric alerts (they email the zone's action group)."
  type        = bool
  default     = true
}

variable "evidence_delete_after_days" {
  description = "Delete evidence blobs this many days after creation, once immutability allows it; null keeps them."
  type        = number
  default     = null
}
