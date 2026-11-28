variable "names" {
  description = "Names from the naming module env output: eventhub_namespace, audit_storage, capture_identity, hub_*, container_*."
  type        = map(string)
}

variable "location" {
  description = "Azure location."
  type        = string
}

variable "resource_group_name" {
  description = "Core resource group."
  type        = string
}

variable "processing_units" {
  description = "Event Hubs Premium processing units: 1 in DEV, 2 in production, production value in UAT for load tests."
  type        = number

  validation {
    condition     = contains([1, 2, 4, 6, 8, 10, 12, 16], var.processing_units)
    error_message = "processing_units must be a valid Event Hubs Premium capacity."
  }
}

variable "hubs" {
  description = "Partitions and retention per hub. Partition count cannot be lowered later; size production from the UAT load test."
  type = object({
    mcp_partitions         = optional(number, 8)
    llm_partitions         = optional(number, 4)
    first_party_partitions = optional(number, 4)
    retention_days         = optional(number, 7)
  })
  default = {}
}

variable "consumer_groups" {
  description = "Consumer groups created on every hub."
  type        = list(string)
  default     = ["usage-cost", "security", "future"]
}

variable "evidence" {
  description = "Evidence retention. Lock only in production, after G4 passes and Compliance sets the period: locking cannot be undone."
  type = object({
    retention_days     = number
    locked             = optional(bool, false)
    cool_after_days    = optional(number, 30)
    archive_after_days = optional(number, 180)
  })

  validation {
    condition     = var.evidence.retention_days >= 1 && var.evidence.cool_after_days < var.evidence.archive_after_days
    error_message = "retention_days must be positive and cool_after_days below archive_after_days."
  }
}

variable "outbox_delete_after_days" {
  description = "Outbox blobs are replayed within hours; anything older is removed."
  type        = number
  default     = 7
}

variable "storage_network_mode" {
  description = "trusted_instance: public endpoint on but denied except for this Event Hubs namespace, the documented way for Capture (G4). private_only: public endpoint off."
  type        = string
  default     = "trusted_instance"

  validation {
    condition     = contains(["trusted_instance", "private_only"], var.storage_network_mode)
    error_message = "storage_network_mode must be trusted_instance or private_only."
  }
}

variable "llm_audit_senders" {
  description = "Principals allowed to send to the LLM audit hub (the APIM managed identity), keyed by a stable name."
  type        = map(string)
  default     = {}
}

variable "private_endpoint" {
  description = "Subnet for private endpoints and optional central DNS zone IDs."
  type = object({
    subnet_id            = string
    eventhub_dns_zone_id = optional(string)
    blob_dns_zone_id     = optional(string)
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
