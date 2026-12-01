variable "name" {
  description = "User-assigned identity name."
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

variable "oidc_issuer_url" {
  description = "OIDC issuer of the AKS cluster the workload runs on."
  type        = string
}

variable "namespace" {
  description = "Kubernetes namespace the workload runs in."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]([-a-z0-9]{0,61}[a-z0-9])?$", var.namespace))
    error_message = "namespace must be a valid Kubernetes namespace name."
  }
}

variable "service_account" {
  description = "Kubernetes service account the workload runs as."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]([-a-z0-9.]{0,251}[a-z0-9])?$", var.service_account))
    error_message = "service_account must be a valid Kubernetes name."
  }
}

variable "role_assignments" {
  description = "Rights the identity gets, by key: an Azure role on a scope."
  type = map(object({
    scope = string
    role  = string
  }))
  default = {}
}
