variable "name" {
  description = "Azure OpenAI account name; also its globally unique subdomain."
  type        = string
}

variable "resource_group_name" {
  description = "Resource group the resources live in."
  type        = string
}

variable "location" {
  description = "Azure location."
  type        = string
}

variable "tags" {
  description = "Tags for every resource."
  type        = map(string)
  default     = {}
}

variable "deployments" {
  description = "Model deployments by deployment name. capacity is in thousands of tokens per minute."
  type = map(object({
    model_name    = string
    model_version = string
    sku_name      = string
    capacity      = number
  }))
  default = {}

  validation {
    condition = alltrue([
      for d in values(var.deployments) :
      contains(["Standard", "GlobalStandard", "DataZoneStandard"], d.sku_name) && d.capacity >= 1
    ])
    error_message = "Each deployment needs sku_name Standard, GlobalStandard or DataZoneStandard, and capacity of at least 1."
  }
}

variable "allowed_ips" {
  description = "Public IPs or ranges allowed to call the models directly. With no IPs and no subnets, public access is off."
  type        = list(string)
  default     = []

  validation {
    condition = alltrue([
      for ip in var.allowed_ips :
      can(regex("^([0-9]{1,3}\\.){3}[0-9]{1,3}(/([0-9]|[12][0-9]|3[0-2]))?$", ip))
    ])
    error_message = "allowed_ips must be IPv4 addresses or CIDR ranges."
  }
}

variable "allowed_subnet_ids" {
  description = "Subnets admitted through their Microsoft.CognitiveServices service endpoint."
  type        = list(string)
  default     = []
}

variable "user_principal_ids" {
  description = "Object IDs that may call the models with an Entra token (Cognitive Services OpenAI User)."
  type        = list(string)
  default     = []
}
