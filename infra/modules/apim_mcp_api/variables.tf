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

variable "token_exchange" {
  description = <<-EOT
    How APIM obtains server tokens for mcp-gateway:
    forwarder_client_id: the platform API, whose federated credential trusts APIM's identity;
    identity_client_id: APIM's user-assigned identity that signs the exchange;
    gateway_identifier_uri: the mcp-gateway API server tokens are issued for.
  EOT
  type = object({
    forwarder_client_id    = string
    identity_client_id     = string
    gateway_identifier_uri = string
  })

  validation {
    condition = (
      can(regex("^[0-9a-f-]{36}$", var.token_exchange.forwarder_client_id)) &&
      can(regex("^[0-9a-f-]{36}$", var.token_exchange.identity_client_id)) &&
      can(regex("^api://[a-z0-9-]+$", var.token_exchange.gateway_identifier_uri))
    )
    error_message = "Client IDs must be GUIDs; gateway_identifier_uri must look like api://<lowercase-name>."
  }
}

variable "calls_per_minute" {
  description = "MCP calls each caller (app and user) may make per minute through APIM."
  type        = number
  default     = 60

  validation {
    condition     = var.calls_per_minute >= 1 && floor(var.calls_per_minute) == var.calls_per_minute
    error_message = "calls_per_minute must be a whole number of at least 1."
  }
}

variable "server_group_ids" {
  description = "For each MCP server, the access groups whose members may reach it. A user token needs one of them in its groups claim; app tokens need the role MCP.Invoke.<server> (D25). A server with no entry is closed to users."
  type        = map(list(string))
  default     = {}

  validation {
    condition = alltrue([
      for server, ids in var.server_group_ids :
      contains(keys(var.servers), server) && alltrue([for id in ids : can(regex("^[0-9a-f-]{36}$", id))])
    ])
    error_message = "server_group_ids keys must be servers in var.servers; group IDs are GUIDs."
  }
}

variable "token_trace" {
  description = "DEV only: replies carry the identity proof APIM signed for the token exchange (header and payload, no signature) in x-gov-apim-assertion, and x-gov-apim-exchange = new or cached. Never in production."
  type        = bool
  default     = false
}

variable "edge_event_fragment" {
  description = "Policy fragment that sends the edge event (apim_logging module), included at every exit."
  type        = string
}
