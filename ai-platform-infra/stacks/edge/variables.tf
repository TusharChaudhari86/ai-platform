variable "zone" {
  description = "nonprod or prod."
  type        = string
}

variable "unique_suffix" {
  description = "Suffix for globally unique names."
  type        = string
}

variable "apim" {
  description = "APIM instance behind the edge, in the APIM owner's subscription (provider azurerm.apim)."
  type = object({
    name                = string
    resource_group_name = string
  })
}

variable "origin_mode" {
  description = "apim: Private Link straight to APIM (v2 tier). application_gateway: Private Link to an internal Application Gateway in front of a classic-tier APIM (G1)."
  type        = string
  default     = "apim"

  validation {
    condition     = contains(["apim", "application_gateway"], var.origin_mode)
    error_message = "origin_mode must be apim or application_gateway."
  }
}

variable "application_gateway" {
  description = "Required when origin_mode is application_gateway: the edge team's gateway and its private frontend configuration."
  type = object({
    id                             = string
    location                       = string
    host_name                      = string
    frontend_ip_configuration_name = string
  })
  default = null

  validation {
    condition     = var.origin_mode == "apim" || var.application_gateway != null
    error_message = "application_gateway is required when origin_mode is application_gateway."
  }
}

variable "route_patterns" {
  description = "MCP paths to expose, for example /dev/ai/mcp/* and /uat/ai/mcp/* in nonprod, /ai/mcp/* on a dedicated production APIM."
  type        = list(string)
}

variable "custom_domain" {
  description = "Public host name on a verified domain."
  type = object({
    host_name   = string
    dns_zone_id = optional(string)
  })
}

variable "allowed_source_cidrs" {
  description = "Anthropic's published egress ranges."
  type        = list(string)
}

variable "tags" {
  description = "Tags on every resource."
  type        = map(string)
}
