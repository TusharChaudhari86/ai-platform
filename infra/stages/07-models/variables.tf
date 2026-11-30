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

# --- Stage 7 only; values in env/<env>/07-models.tfvars ---

variable "model_deployments" {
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
      for d in values(var.model_deployments) :
      contains(["Standard", "GlobalStandard", "DataZoneStandard"], d.sku_name) && d.capacity >= 1
    ])
    error_message = "Each deployment needs sku_name Standard, GlobalStandard or DataZoneStandard, and capacity of at least 1."
  }
}

variable "openai_allowed_ips" {
  description = "Public IPs or ranges allowed to call the models directly, for example your laptop for testing. Empty means public access off."
  type        = list(string)
  default     = []

  validation {
    condition = alltrue([
      for ip in var.openai_allowed_ips :
      can(regex("^([0-9]{1,3}\\.){3}[0-9]{1,3}(/([0-9]|[12][0-9]|3[0-2]))?$", ip))
    ])
    error_message = "openai_allowed_ips must be IPv4 addresses or CIDR ranges."
  }
}

variable "openai_allowed_subnets" {
  description = "Stage 2 subnet keys admitted through their Microsoft.CognitiveServices service endpoint, for example apim."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for k in var.openai_allowed_subnets : contains(["aks_system", "aks_user", "apim"], k)])
    error_message = "openai_allowed_subnets entries must be aks_system, aks_user or apim."
  }
}
