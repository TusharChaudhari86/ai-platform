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

# --- Stage 12 only; values in env/<env>/12-identities.tfvars ---

variable "mcp_gateway_namespace" {
  description = "Kubernetes namespace mcp-gateway runs in. Must match its Helm release."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]([-a-z0-9]{0,61}[a-z0-9])?$", var.mcp_gateway_namespace))
    error_message = "mcp_gateway_namespace must be a valid Kubernetes namespace name."
  }
}

variable "mcp_gateway_service_account" {
  description = "Kubernetes service account mcp-gateway runs as. Must match its Helm release."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]([-a-z0-9.]{0,251}[a-z0-9])?$", var.mcp_gateway_service_account))
    error_message = "mcp_gateway_service_account must be a valid Kubernetes name."
  }
}

variable "evidence_retention_days" {
  description = "Days blobs in the evidence container cannot be changed or deleted."
  type        = number
  default     = 365

  validation {
    condition     = var.evidence_retention_days >= 1 && var.evidence_retention_days <= 146000
    error_message = "evidence_retention_days must be from 1 to 146000."
  }
}

variable "evidence_policy_locked" {
  description = "Lock the immutability policy. A locked policy can never be shortened or removed, and the container cannot be deleted while it holds blobs."
  type        = bool
  default     = true
}
