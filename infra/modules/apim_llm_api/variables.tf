variable "api_management_name" {
  description = "APIM instance the API is published on."
  type        = string
}

variable "resource_group_name" {
  description = "Resource group of the APIM instance."
  type        = string
}

variable "environment" {
  description = "Environment name, shown in the API's display name."
  type        = string
}

variable "tenant_id" {
  description = "Entra tenant whose tokens are accepted."
  type        = string
}

variable "audience_client_id" {
  description = "Client ID of the platform API; accepted token audience."
  type        = string
}

variable "audience_uri" {
  description = "Identifier URI of the platform API; accepted token audience."
  type        = string
}

variable "kill_switch" {
  description = "Names of the kill-switch named values (from the apim_kill_switch module)."
  type = object({
    global    = string
    blocklist = string
  })
}

variable "path" {
  description = "URL path of the API on the gateway."
  type        = string
  default     = "ai/llm"
}

variable "backend_url" {
  description = "Azure OpenAI base URL, for example https://<account>.openai.azure.com/openai."
  type        = string

  validation {
    condition     = can(regex("^https://", var.backend_url))
    error_message = "backend_url must start with https://."
  }
}

variable "event_hubs_namespace_name" {
  description = "Event Hubs namespace that receives audit records."
  type        = string
}

variable "event_hub_name" {
  description = "Event hub that receives LLM audit records."
  type        = string
}

variable "tokens_per_minute" {
  description = "Tokens per minute each caller (user or app) may use."
  type        = number
  default     = 10000

  validation {
    condition     = var.tokens_per_minute >= 100
    error_message = "tokens_per_minute must be at least 100."
  }
}
