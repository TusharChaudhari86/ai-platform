variable "platform_api_name" {
  description = "Display name of the platform API app registration."
  type        = string
}

variable "identifier_uri" {
  description = "Identifier URI callers request tokens for, for example api://aiplat-platform-api-dev."
  type        = string

  validation {
    condition     = can(regex("^api://[a-z0-9-]+$", var.identifier_uri))
    error_message = "identifier_uri must look like api://<lowercase-name>."
  }
}

variable "vdi_client_name" {
  description = "Display name of the public client developer tools use."
  type        = string
}

variable "owner_object_ids" {
  description = "Object IDs that own the app registrations and service principals."
  type        = list(string)

  validation {
    condition     = length(var.owner_object_ids) > 0
    error_message = "Give at least one owner."
  }
}

variable "assigned_principal_object_ids" {
  description = "Users or groups that may use the platform (default access). Assignment is required for everyone."
  type        = list(string)
  default     = []
}

variable "preauthorize_azure_cli" {
  description = "Let the Azure CLI request tokens for the platform API without a consent prompt, for testing from a laptop. Off for production."
  type        = bool
  default     = false
}
