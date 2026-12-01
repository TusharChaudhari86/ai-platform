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

variable "path_prefix" {
  description = "URL path prefix; each server is published at <path_prefix>/<server> (plan D14)."
  type        = string
  default     = "ai/mcp"
}

variable "servers" {
  description = "MCP servers by name. backend_url is mcp-gateway's address for that server inside the VNet."
  type = map(object({
    backend_url = string
  }))

  validation {
    condition = alltrue([
      for name, s in var.servers :
      can(regex("^[a-z][a-z0-9-]{1,30}$", name)) && can(regex("^https?://", s.backend_url))
    ])
    error_message = "Server names must be lowercase letters, digits and hyphens; backend_url must start with http:// or https://."
  }
}
