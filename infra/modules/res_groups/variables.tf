variable "name_prefix" {
  description = "Group name prefix from the naming module, for example RES-AIPLAT-DEV; groups are named <prefix>-<KEY>."
  type        = string

  validation {
    condition     = can(regex("^[A-Z][A-Z0-9-]+$", var.name_prefix))
    error_message = "name_prefix must be upper case letters, digits and hyphens."
  }
}

variable "groups" {
  description = <<-EOT
    Access groups by key. llm_models: model deployment names; mcp_servers: MCP
    server names; sso_apps: onboarding manifest names of SSO frontends.
  EOT
  type = map(object({
    description = optional(string, "")
    llm_models  = optional(list(string), [])
    mcp_servers = optional(list(string), [])
    sso_apps    = optional(list(string), [])
  }))

  validation {
    condition = alltrue([
      for key, g in var.groups :
      can(regex("^[A-Z][A-Z0-9-]{1,30}$", key)) &&
      length(concat(g.llm_models, g.mcp_servers, g.sso_apps)) > 0
    ])
    error_message = "Group keys are upper case letters, digits and hyphens (for example LLM); each group grants at least one model, MCP server or SSO app."
  }
}

variable "owner_object_ids" {
  description = "Object IDs that own the groups; owners may add and remove members. Required when create is true."
  type        = list(string)
  default     = []

  validation {
    condition     = !var.create || length(var.owner_object_ids) > 0
    error_message = "Give at least one owner when creating the groups."
  }
}

variable "create" {
  description = "true creates the groups; false looks up existing groups by name, for stacks that only enforce access."
  type        = bool
  default     = true
}
