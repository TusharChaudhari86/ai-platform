# --- Common: every stage declares these; values in env/<env>/common.tfvars ---

variable "subscription_id" {
  description = "Subscription for this zone's resources."
  type        = string

  validation {
    condition     = can(regex("^[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}$", var.subscription_id))
    error_message = "subscription_id must be a lowercase GUID."
  }
}

variable "tenant_id" {
  description = "Entra tenant ID."
  type        = string

  validation {
    condition     = can(regex("^[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}$", var.tenant_id))
    error_message = "tenant_id must be a lowercase GUID."
  }
}

variable "environment" {
  description = "dev, uat or prod."
  type        = string
}

variable "location" {
  description = "Azure location."
  type        = string
}

variable "unique_suffix" {
  description = "2 to 6 character organisation code for globally unique names."
  type        = string
}

variable "tags" {
  description = "Required tags except env, which is added from environment."
  type        = map(string)

  validation {
    condition     = alltrue([for key in ["owner", "data-class", "cost-centre"] : contains(keys(var.tags), key) && trimspace(lookup(var.tags, key, "")) != ""])
    error_message = "tags must set owner, data-class and cost-centre."
  }
}

# --- Stage 14 only; values in env/<env>/14-apim-mcp.tfvars ---

variable "mcp_servers" {
  description = "MCP servers published through APIM, by server name (plan D14: one path per server, /ai/mcp/<name>). backend_url is mcp-gateway's address for that server inside the VNet."
  type = map(object({
    backend_url = string
  }))

  validation {
    condition = alltrue([
      for name, s in var.mcp_servers :
      can(regex("^[a-z][a-z0-9-]{1,30}$", name)) && can(regex("^https?://", s.backend_url))
    ])
    error_message = "Server names must be lowercase letters, digits and hyphens; backend_url must start with http:// or https://."
  }
}
