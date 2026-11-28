variable "apim" {
  description = "Existing APIM instance. Never owned by this module (plan D4)."
  type = object({
    id                  = string
    name                = string
    resource_group_name = string
  })
}

variable "name_prefix" {
  description = "Prefix of every APIM object, aiplat-<env> (from the naming module)."
  type        = string

  validation {
    condition     = can(regex("^aiplat-(dev|uat|prod)$", var.name_prefix))
    error_message = "name_prefix must be aiplat-dev, aiplat-uat or aiplat-prod; the plan check rejects any other APIM name."
  }
}

variable "path_prefix" {
  description = "Environment segment in API paths when one APIM instance hosts several environments, for example dev. Empty on a dedicated instance."
  type        = string
  default     = ""

  validation {
    condition     = var.path_prefix == "" || can(regex("^[a-z]+$", var.path_prefix))
    error_message = "path_prefix must be empty or lowercase letters."
  }
}

variable "tenant_id" {
  description = "Entra tenant ID."
  type        = string
}

variable "audiences" {
  description = "Accepted token audiences: the platform API identifier URI and client ID."
  type        = list(string)

  validation {
    condition     = length(var.audiences) > 0
    error_message = "At least one audience is required."
  }
}

variable "mcp" {
  description = "MCP API. Null until the cluster exists (M2 applies without it)."
  type = object({
    backend_url           = string
    user_calls_per_minute = optional(number, 120)
    app_calls_per_minute  = optional(number, 600)
    timeout_seconds       = optional(number, 300)
  })
  default = null
}

variable "llm" {
  description = "LLM API in front of the model backend, with its audit logger."
  type = object({
    backend_url                = string
    standard_tokens_per_minute = optional(number, 20000)
    high_tokens_per_minute     = optional(number, 100000)
    timeout_seconds            = optional(number, 120)
    audit = object({
      eventhub_namespace_fqdn = string
      eventhub_name           = string
      identity_client_id      = optional(string)
    })
  })
  default = null
}

variable "revision" {
  description = "API revision. Production changes go to a new revision first (plan §5)."
  type        = string
  default     = "1"
}
