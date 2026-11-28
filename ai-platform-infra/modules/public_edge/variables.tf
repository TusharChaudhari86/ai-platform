variable "name" {
  description = "Front Door profile name, from the naming module."
  type        = string
}

variable "resource_group_name" {
  description = "Edge resource group created by bootstrap."
  type        = string
}

variable "origins" {
  description = "Private origins by key, highest priority first. APIM v2 uses target_type Gateway; on a classic tier the target is an internal Application Gateway and target_type is its frontend IP configuration name (plan §9.5)."
  type = map(object({
    host_name              = string
    private_link_target_id = string
    private_link_location  = string
    target_type            = optional(string, "Gateway")
    priority               = optional(number, 1)
  }))

  validation {
    condition     = length(var.origins) > 0
    error_message = "At least one origin is required."
  }
}

variable "custom_domain" {
  description = "Public host name for the connector, on a verified domain."
  type = object({
    host_name   = string
    dns_zone_id = optional(string)
  })
}

variable "route_patterns" {
  description = "Paths routed to APIM; only MCP paths, for example /dev/ai/mcp/*."
  type        = list(string)

  validation {
    condition     = length(var.route_patterns) > 0 && alltrue([for p in var.route_patterns : startswith(p, "/") && endswith(p, "/*") && strcontains(p, "/ai/mcp")])
    error_message = "route_patterns must be MCP paths that start with / and end with /*."
  }
}

variable "allowed_source_cidrs" {
  description = "Only these ranges reach the origin: Anthropic's published egress ranges (G7)."
  type        = list(string)

  validation {
    condition     = length(var.allowed_source_cidrs) > 0 && alltrue([for c in var.allowed_source_cidrs : can(cidrhost(c, 0))])
    error_message = "allowed_source_cidrs must be a non-empty list of CIDR ranges."
  }
}

variable "health_probe_path" {
  description = "APIM gateway health endpoint."
  type        = string
  default     = "/status-0123456789abcdef"
}

variable "tags" {
  description = "Tags on every resource."
  type        = map(string)
}
