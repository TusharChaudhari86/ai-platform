variable "environment" {
  description = "dev, uat or prod."
  type        = string

  validation {
    condition     = contains(["dev", "uat", "prod"], var.environment)
    error_message = "environment must be dev, uat or prod."
  }
}

variable "tenant_id" {
  description = "Entra tenant ID."
  type        = string
}

variable "identifier_uri" {
  description = "Application ID URI, fixed after G7: api://<tenant-id>/ai-platform-<env> by default, or the public gateway URL on a verified domain."
  type        = string

  validation {
    condition     = startswith(var.identifier_uri, "api://") || startswith(var.identifier_uri, "https://")
    error_message = "identifier_uri must start with api:// or https://."
  }
}

variable "owner_object_ids" {
  description = "Extra owners of the platform API, keyed by a stable name. Include the apply-onboarding identity so the onboarding root can add roles and pre-authorisations."
  type        = map(string)
  default     = {}
}

variable "obo_trusted_identities" {
  description = "Gateway managed identity principal IDs per region that may act as this application's credential for on-behalf-of. Empty until the cluster exists."
  type        = map(string)
  default     = {}
}

variable "clients" {
  description = "Client registrations owned by the platform."
  type = object({
    vdi_enabled             = optional(bool, true)
    connector_enabled       = optional(bool, true)
    connector_redirect_uris = optional(list(string), ["https://claude.ai/api/mcp/auth_callback", "https://claude.com/api/mcp/auth_callback"])
  })
  default = {}
}
