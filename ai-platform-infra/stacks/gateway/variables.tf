variable "environment" {
  description = "dev, uat or prod."
  type        = string
}

variable "zone" {
  description = "Trust zone hosting the environment."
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

variable "identifier_uri" {
  description = "Platform API identifier URI, fixed after G7."
  type        = string
}

variable "apim" {
  description = "Existing APIM instance in the APIM owner's subscription (provider azurerm.apim)."
  type = object({
    name                = string
    resource_group_name = string
  })
}

variable "path_prefix" {
  description = "Environment path segment on a shared APIM instance (dev, uat); empty on a dedicated one."
  type        = string
  default     = ""
}

variable "regions" {
  description = "Locations where this environment runs; the first is primary."
  type        = list(string)

  validation {
    condition     = length(var.regions) > 0
    error_message = "At least one region is required."
  }
}

variable "mcp" {
  description = "MCP API. Leave disabled until the cluster stack has created the gateway identities (M2)."
  type = object({
    enabled               = optional(bool, false)
    backend_url           = optional(string)
    user_calls_per_minute = optional(number, 120)
    app_calls_per_minute  = optional(number, 600)
  })
  default = {}

  validation {
    condition     = !var.mcp.enabled || try(startswith(var.mcp.backend_url, "https://"), false)
    error_message = "An enabled MCP API needs an https backend_url (the gateway route on the cluster's private ingress)."
  }
}

variable "llm" {
  description = "Token quotas per tier."
  type = object({
    standard_tokens_per_minute = optional(number, 20000)
    high_tokens_per_minute     = optional(number, 100000)
  })
  default = {}
}

variable "owner_object_ids" {
  description = "Extra owners of the platform API; must include the apply-onboarding identity's principal ID."
  type        = map(string)
}

variable "clients" {
  description = "Platform-owned client registrations; see modules/platform_api."
  type = object({
    vdi_enabled       = optional(bool, true)
    connector_enabled = optional(bool, true)
  })
  default = {}
}
