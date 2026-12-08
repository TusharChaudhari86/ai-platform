variable "resource_group_name" {
  description = "Resource group the resources live in."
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

variable "namespace_name" {
  description = "Event Hubs namespace name."
  type        = string
}

variable "event_hubs" {
  description = "Event hubs to create, by key, with their names."
  type        = map(string)
}

variable "storage_account_name" {
  description = "Evidence storage account name."
  type        = string
}

variable "outbox_container_name" {
  description = "Container for events a sender could not deliver yet."
  type        = string
  default     = "outbox"
}

variable "evidence_container_name" {
  description = "Container Event Hubs Capture writes to; immutable."
  type        = string
  default     = "evidence"
}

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
  description = "Days events stay in each hub. Long-term copies go to evidence storage through Capture."
  type        = number
  default     = 7

  validation {
    condition     = var.event_hub_retention_days >= 1 && var.event_hub_retention_days <= 7
    error_message = "event_hub_retention_days must be from 1 to 7."
  }
}

variable "capture_enabled" {
  description = "Event Hubs Capture copies every event into the evidence container (plan D7). Costs about USD 0.10 an hour on Standard."
  type        = bool
  default     = true
}

variable "event_hubs_allowed_subnet_ids" {
  description = "Subnets admitted to Event Hubs through their Microsoft.EventHub service endpoint. Empty means public access off."
  type        = list(string)
  default     = []
}

variable "event_hubs_allowed_ips" {
  description = "Public IPs or CIDR ranges admitted to Event Hubs, for operators reading the audit stream from a laptop. Empty in production."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for ip in var.event_hubs_allowed_ips : can(regex("^([0-9]{1,3}\\.){3}[0-9]{1,3}(/([0-9]|[12][0-9]|3[0-2]))?$", ip))])
    error_message = "event_hubs_allowed_ips must be IPv4 addresses or CIDR ranges."
  }
}

variable "event_hubs_reader_principal_ids" {
  description = "Object IDs that may read every audit hub (Azure Event Hubs Data Receiver on the namespace). Read only: they cannot send or manage."
  type        = list(string)
  default     = []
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

variable "evidence_allowed_subnet_ids" {
  description = "Subnets admitted to the evidence storage account through their Microsoft.Storage service endpoint."
  type        = list(string)
  default     = []
}

variable "evidence_retention_days" {
  description = "Days blobs in the evidence container cannot be changed or deleted."
  type        = number
  default     = 365

  validation {
    condition     = var.evidence_retention_days >= 1 && var.evidence_retention_days <= 146000
    error_message = "evidence_retention_days must be from 1 to 146000."
  }
}

variable "evidence_policy_locked" {
  description = "Lock the immutability policy. A locked policy can never be shortened or removed."
  type        = bool
  default     = true
}

variable "consumer_groups" {
  description = "Consumer groups created on every hub, besides $Default."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for g in var.consumer_groups : can(regex("^[A-Za-z0-9][A-Za-z0-9._-]{0,49}$", g)) && g != "$Default"])
    error_message = "Consumer group names are letters, digits, dot, dash and underscore, at most 50 characters, and not $Default."
  }
}

variable "extra_container_names" {
  description = "More private containers in the evidence account, by key (not immutable)."
  type        = map(string)
  default     = {}
}

variable "evidence_delete_after_days" {
  description = "Delete evidence blobs this many days after creation; null keeps them. Must not be shorter than evidence_retention_days."
  type        = number
  default     = null

  validation {
    condition     = var.evidence_delete_after_days == null || try(var.evidence_delete_after_days >= var.evidence_retention_days, false)
    error_message = "evidence_delete_after_days must be at least evidence_retention_days."
  }
}

variable "event_hub_sender_principal_ids" {
  description = "Object IDs that may send to one hub (Azure Event Hubs Data Sender on that hub), by hub key."
  type        = map(list(string))
  default     = {}

  validation {
    condition     = alltrue([for hub in keys(var.event_hub_sender_principal_ids) : contains(keys(var.event_hubs), hub)])
    error_message = "event_hub_sender_principal_ids keys must be hub keys of event_hubs."
  }
}
