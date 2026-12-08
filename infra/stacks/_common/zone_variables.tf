# Variables every stack declares; values come from environments/<zone>/zone.tfvars.
# This file is linked into each stack as common_zone.tf: edit it here only.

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

variable "zone" {
  description = "Trust zone: nonprod or prod."
  type        = string
}

# tflint-ignore: terraform_unused_declarations
variable "environments" {
  description = "Environments that belong to this zone. Read by ./tf to find an environment's zone."
  type        = list(string)
}

variable "location" {
  description = "Azure location."
  type        = string
}

variable "unique_token" {
  description = "Appended to globally unique names only, when a name is already taken."
  type        = string
  default     = ""
}

# tflint-ignore: terraform_unused_declarations
variable "tags" {
  description = "Required tags except env, which each stack adds."
  type        = map(string)

  validation {
    condition     = alltrue([for key in ["owner", "data-class", "cost-centre"] : contains(keys(var.tags), key) && trimspace(lookup(var.tags, key, "")) != ""])
    error_message = "tags must set owner, data-class and cost-centre."
  }
}

# tflint-ignore: terraform_unused_declarations
variable "operator_object_ids" {
  description = "Entra object IDs of the people who operate this zone. They get the operator role assignments, so access does not depend on who runs Terraform."
  type        = list(string)

  validation {
    condition     = length(var.operator_object_ids) > 0 && alltrue([for id in var.operator_object_ids : can(regex("^[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}$", id))])
    error_message = "operator_object_ids must list at least one lowercase GUID."
  }
}

# tflint-ignore: terraform_unused_declarations
variable "operator_ips" {
  description = "Public IPs (or ranges up to /30) operators work from. Admitted by the state account and, where a stack allows it, by Key Vault and Azure OpenAI."
  type        = list(string)

  validation {
    condition = alltrue([
      for ip in var.operator_ips :
      can(regex("^([0-9]{1,3}\\.){3}[0-9]{1,3}(/([0-9]|[12][0-9]|30))?$", ip))
    ])
    error_message = "operator_ips must be IPv4 addresses or ranges up to /30; storage firewall rules do not accept /31 or /32."
  }
}

# tflint-ignore: terraform_unused_declarations
variable "container_registry_enabled" {
  description = "Create the zone's container registry and let AKS nodes pull from it. false: no registry; images come from an external registry with an image pull secret (DEV: GitHub Container Registry)."
  type        = bool
  default     = true
}
