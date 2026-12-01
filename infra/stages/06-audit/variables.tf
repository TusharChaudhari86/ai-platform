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

# --- Stage 6 only; values in env/<env>/06-audit.tfvars ---

variable "event_hubs_sku" {
  description = "Standard or Premium (plan D11). Basic is not offered: it has no Capture."
  type        = string
  default     = "Standard"

  validation {
    condition     = contains(["Standard", "Premium"], var.event_hubs_sku)
    error_message = "event_hubs_sku must be Standard or Premium."
  }
}

variable "event_hubs_capacity" {
  description = "Throughput units (Standard) or processing units (Premium)."
  type        = number
  default     = 1

  validation {
    condition     = var.event_hubs_capacity >= 1 && var.event_hubs_capacity <= 20
    error_message = "event_hubs_capacity must be from 1 to 20."
  }
}

variable "event_hub_retention_days" {
  description = "Days events stay in each hub. Long-term copies go to evidence storage through Capture (stage 12)."
  type        = number
  default     = 7

  validation {
    condition     = var.event_hub_retention_days >= 1 && var.event_hub_retention_days <= 7
    error_message = "event_hub_retention_days must be from 1 to 7."
  }
}

variable "evidence_replication" {
  description = "Replication of the evidence storage account."
  type        = string
  default     = "ZRS"

  validation {
    condition     = contains(["LRS", "ZRS", "GRS", "GZRS"], var.evidence_replication)
    error_message = "evidence_replication must be LRS, ZRS, GRS or GZRS."
  }
}

variable "event_hubs_allowed_subnets" {
  description = "Stage 2 subnet keys admitted through their Microsoft.EventHub service endpoint, for example aks_system and apim."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for k in var.event_hubs_allowed_subnets : contains(["aks_system", "aks_user", "apim"], k)])
    error_message = "event_hubs_allowed_subnets entries must be aks_system, aks_user or apim."
  }
}

variable "evidence_allowed_subnets" {
  description = "Stage 2 subnet keys admitted to the evidence storage account through their Microsoft.Storage service endpoint, for example aks_system."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for k in var.evidence_allowed_subnets : contains(["aks_system", "aks_user", "apim"], k)])
    error_message = "evidence_allowed_subnets entries must be aks_system, aks_user or apim."
  }
}

variable "capture_enabled" {
  description = "Event Hubs Capture copies every event into the evidence container (plan D7). Costs about USD 0.10 an hour on Standard."
  type        = bool
  default     = true
}
