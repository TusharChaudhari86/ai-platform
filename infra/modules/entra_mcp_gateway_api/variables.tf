variable "name" {
  description = "Display name of the mcp-gateway API app registration."
  type        = string
}

variable "identifier_uri" {
  description = "Identifier URI of the mcp-gateway API, for example api://aiplat-mcp-gateway-dev. Server tokens are issued for it."
  type        = string

  validation {
    condition     = can(regex("^api://[a-z0-9-]+$", var.identifier_uri))
    error_message = "identifier_uri must look like api://<lowercase-name>."
  }
}

variable "owner_object_ids" {
  description = "Object IDs that own the app registration and service principal."
  type        = list(string)

  validation {
    condition     = length(var.owner_object_ids) > 0
    error_message = "Give at least one owner."
  }
}

variable "assigned_principal_object_ids" {
  description = "Users or groups that may reach MCP servers; they get the MCP.Use role, which APIM and mcp-gateway require. Groups need Entra ID P1."
  type        = list(string)
  default     = []
}

variable "forwarder" {
  description = "The app that exchanges callers' tokens for server tokens: the platform API, whose credential APIM holds."
  type = object({
    client_id                   = string
    service_principal_object_id = string
  })
}
