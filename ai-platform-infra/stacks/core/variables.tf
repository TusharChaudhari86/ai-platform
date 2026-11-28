variable "environment" {
  description = "dev, uat or prod."
  type        = string
}

variable "zone" {
  description = "Trust zone hosting the environment."
  type        = string
}

variable "location" {
  description = "Azure location of this regional apply."
  type        = string
}

variable "unique_suffix" {
  description = "Suffix for globally unique names."
  type        = string
}

variable "tenant_id" {
  description = "Entra tenant ID."
  type        = string
}

variable "apim_principal_id" {
  description = "Object ID of the APIM managed identity (M0 inventory). It alone may call the models and send LLM audit events."
  type        = string
}

variable "private_dns_zone_ids" {
  description = "Central private DNS zones; null where Azure Policy creates records."
  type = object({
    vault    = optional(string)
    eventhub = optional(string)
    blob     = optional(string)
    openai   = optional(string)
  })
  default = {}
}

variable "log_analytics_workspace_id" {
  description = "Workspace for diagnostics. Null uses the landing workspace for this zone and region."
  type        = string
  default     = null
}

variable "key_vault_sku" {
  description = "standard or premium."
  type        = string
  default     = "standard"
}

variable "audit" {
  description = "Audit sizing and evidence retention; see modules/audit."
  type = object({
    processing_units        = number
    evidence_retention_days = number
    evidence_locked         = optional(bool, false)
    storage_network_mode    = optional(string, "trusted_instance")
    mcp_partitions          = optional(number, 8)
  })
}

variable "models" {
  description = "Model account kind and deployments."
  type = object({
    kind = optional(string, "OpenAI")
    deployments = map(object({
      model_name    = string
      model_version = string
      model_format  = optional(string, "OpenAI")
      sku_name      = optional(string, "GlobalStandard")
      capacity      = number
    }))
  })
}

variable "alert_emails" {
  description = "Recipients of platform alerts, keyed by a stable name."
  type        = map(string)
  default     = {}
}

variable "tags" {
  description = "Tags on every resource."
  type        = map(string)
}
