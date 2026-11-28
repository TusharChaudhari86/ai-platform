variable "name" {
  description = "Account name and custom subdomain, from the naming module."
  type        = string
}

variable "location" {
  description = "Azure location."
  type        = string
}

variable "resource_group_name" {
  description = "Core resource group."
  type        = string
}

variable "kind" {
  description = "OpenAI for Azure OpenAI, AIServices for Foundry."
  type        = string
  default     = "OpenAI"

  validation {
    condition     = contains(["OpenAI", "AIServices"], var.kind)
    error_message = "kind must be OpenAI or AIServices."
  }
}

variable "deployments" {
  description = "Model deployments keyed by deployment name."
  type = map(object({
    model_name    = string
    model_version = string
    model_format  = optional(string, "OpenAI")
    sku_name      = optional(string, "GlobalStandard")
    capacity      = number
  }))
}

variable "invokers" {
  description = "Principals granted Cognitive Services OpenAI User, keyed by a stable name. The APIM managed identity is the only expected invoker."
  type        = map(string)
}

variable "private_endpoint" {
  description = "Subnet for the private endpoint and, optionally, the central private DNS zone ID."
  type = object({
    subnet_id   = string
    dns_zone_id = optional(string)
  })
}

variable "log_analytics_workspace_id" {
  description = "Workspace for diagnostic logs. Null skips diagnostics."
  type        = string
  default     = null
}

variable "tags" {
  description = "Tags on every resource."
  type        = map(string)
}
