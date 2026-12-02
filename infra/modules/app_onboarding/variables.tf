variable "manifest_dir" {
  description = "Folder with one YAML manifest per application (absolute path, or relative to where Terraform runs)."
  type        = string
}

variable "platform_api_identifier_uri" {
  description = "Identifier URI of the platform API the apps are granted roles on."
  type        = string
}

variable "owner_object_ids" {
  description = "Object IDs that own registrations the platform creates for test fixtures."
  type        = list(string)
  default     = []
}

variable "sso_group_ids" {
  description = "For each SSO frontend (manifest name), the access groups whose members may sign in to it. An SSO frontend the platform registers requires assignment, so nobody else can."
  type        = map(list(string))
  default     = {}
}

variable "platform_resources" {
  description = "Model deployments and MCP servers the platform offers; manifests may ask only for these (one app role each on the platform API)."
  type = object({
    llm_models  = optional(list(string), [])
    mcp_servers = optional(list(string), [])
  })
  default = {}
}
