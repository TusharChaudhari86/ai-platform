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

variable "assigned_group_ids" {
  description = "Access groups that grant MCP servers, by key (for example MCP = <object ID>); assigned so they appear in users' server tokens. Keys must be known at plan time."
  type        = map(string)
  default     = {}
}

variable "group_membership_claims" {
  description = "Which groups go in the server token's groups claim. ApplicationGroup: only groups assigned to this API."
  type        = list(string)
  default     = ["ApplicationGroup"]

  validation {
    condition     = alltrue([for c in var.group_membership_claims : contains(["None", "SecurityGroup", "DirectoryRole", "ApplicationGroup", "All"], c)])
    error_message = "group_membership_claims values are None, SecurityGroup, DirectoryRole, ApplicationGroup or All."
  }
}

variable "forwarder" {
  description = "The app that exchanges callers' tokens for server tokens: the platform API, whose credential APIM holds."
  type = object({
    client_id                   = string
    service_principal_object_id = string
  })
}
