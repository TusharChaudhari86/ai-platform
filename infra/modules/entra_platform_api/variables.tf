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
  description = "Users (operators) that may get a platform token directly (default access). Assignment is required for everyone."
  type        = list(string)
  default     = []
}

variable "preauthorize_azure_cli" {
  description = "Let the Azure CLI request tokens for the platform API without a consent prompt, for testing from a laptop. Off for production."
  type        = bool
  default     = false
}

variable "assigned_group_ids" {
  description = "Access groups by key (for example LLM = <object ID>); their members may get a platform token. Keys must be known at plan time."
  type        = map(string)
  default     = {}
}

variable "group_membership_claims" {
  description = "Which groups go in the token's groups claim. ApplicationGroup: only groups assigned to the platform API, so unrelated groups never cause an overage."
  type        = list(string)
  default     = ["ApplicationGroup"]

  validation {
    condition     = alltrue([for c in var.group_membership_claims : contains(["None", "SecurityGroup", "DirectoryRole", "ApplicationGroup", "All"], c)])
    error_message = "group_membership_claims values are None, SecurityGroup, DirectoryRole, ApplicationGroup or All."
  }
}

variable "llm_models" {
  description = "Model deployments applications may be granted; each gets the app role LLM.Invoke.<model>."
  type        = list(string)
  default     = []
}

variable "mcp_servers" {
  description = "MCP servers applications may be granted; each gets the app role MCP.Invoke.<server>."
  type        = list(string)
  default     = []
}
