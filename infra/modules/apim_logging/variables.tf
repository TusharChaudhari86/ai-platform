variable "api_management_id" {
  description = "APIM instance resource ID."
  type        = string
}

variable "api_management_name" {
  description = "APIM instance name."
  type        = string
}

variable "resource_group_name" {
  description = "Resource group of the APIM instance."
  type        = string
}

variable "environment" {
  description = "Environment name, put in every event's source and environment."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9]{1,15}$", var.environment))
    error_message = "environment must be lowercase letters and digits."
  }
}

variable "event_hubs_namespace_name" {
  description = "Event Hubs namespace of the audit hubs."
  type        = string
}

variable "event_hub_names" {
  description = "Hub each API's events go to: llm and mcp (the existing audit hubs, logging plan L1)."
  type = object({
    llm = string
    mcp = string
  })
}

variable "log_user_upn" {
  description = "Put the user's principal name in edge events (personal data; logging plan L6)."
  type        = bool
  default     = false
}

variable "log_client_ip" {
  description = "Put the caller's IP address in edge events (personal data; logging plan L6)."
  type        = bool
  default     = false
}
