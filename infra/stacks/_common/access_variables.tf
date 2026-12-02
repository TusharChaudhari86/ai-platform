# Declared by the stacks that create or check access groups (identity, gateway,
# onboarding); value from environments/<env>/access.tfvars, which ./tf passes
# to every stack that links this file as common_access.tf. Edit it here only.

variable "res_groups" {
  description = <<-EOT
    Entra security groups that grant access to platform resources, by key; each
    becomes the group <RES prefix>-<KEY>, for example RES-AIPLAT-DEV-LLM.
    llm_models: model deployment names its members may call;
    mcp_servers: MCP servers its members may reach;
    sso_apps: onboarding manifests (file names) of SSO frontends its members may sign in to.
    Membership is not managed here: the access request process adds and removes members.
  EOT
  type = map(object({
    description = optional(string, "")
    llm_models  = optional(list(string), [])
    mcp_servers = optional(list(string), [])
    sso_apps    = optional(list(string), [])
  }))
  default = {}

  validation {
    condition = alltrue([
      for key, g in var.res_groups :
      can(regex("^[A-Z][A-Z0-9-]{1,30}$", key)) &&
      length(concat(g.llm_models, g.mcp_servers, g.sso_apps)) > 0
    ])
    error_message = "Group keys are upper case letters, digits and hyphens (for example LLM); each group grants at least one model, MCP server or SSO app."
  }
}

variable "platform_resources" {
  description = <<-EOT
    Model deployments and MCP servers the platform offers. Each gets its own app
    role on the platform API, LLM.Invoke.<model> and MCP.Invoke.<server>, which
    onboarding manifests ask for (plan D25); access groups and manifests may grant
    only what is listed here.
  EOT
  type = object({
    llm_models  = optional(list(string), [])
    mcp_servers = optional(list(string), [])
  })
  default = {}

  validation {
    condition = alltrue([
      for name in concat(var.platform_resources.llm_models, var.platform_resources.mcp_servers) :
      can(regex("^[a-z0-9][a-z0-9._-]{0,63}$", name))
    ])
    error_message = "Model and MCP server names are lower case letters, digits, dots, underscores and hyphens (they become part of an app role value)."
  }
}
