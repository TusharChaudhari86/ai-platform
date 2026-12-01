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

# --- Stage 15 only; values in env/<env>/15-monitoring.tfvars ---

variable "diagnostic_log_categories" {
  description = "Log categories sent to the stage 3 workspace, by resource. An empty list sends nothing for that resource."
  type        = map(list(string))
  default = {
    key_vault      = ["AuditEvent"]
    apim           = ["GatewayLogs"]
    openai         = ["Audit", "RequestResponse"]
    event_hubs     = ["OperationalLogs"]
    aks            = ["kube-audit-admin", "guard"]
    registry       = ["ContainerRegistryLoginEvents", "ContainerRegistryRepositoryEvents"]
    state_blobs    = ["StorageWrite", "StorageDelete"]
    evidence_blobs = ["StorageWrite", "StorageDelete"]
  }

  validation {
    condition     = alltrue([for k in keys(var.diagnostic_log_categories) : contains(["key_vault", "apim", "openai", "event_hubs", "aks", "registry", "state_blobs", "evidence_blobs"], k)])
    error_message = "diagnostic_log_categories keys must be key_vault, apim, openai, event_hubs, aks, registry, state_blobs or evidence_blobs."
  }
}

variable "alert_email" {
  description = "Mailbox for alerts and budget warnings."
  type        = string

  validation {
    condition     = can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", var.alert_email))
    error_message = "alert_email must be an email address."
  }
}

variable "monthly_budget" {
  description = "Monthly cost budget for the subscription, in its billing currency. Warnings at 80% and 100% of actual cost and 100% of forecast."
  type        = number

  validation {
    condition     = var.monthly_budget > 0
    error_message = "monthly_budget must be greater than 0."
  }
}

variable "budget_start_date" {
  description = "First day of the first budget month, YYYY-MM-01. Azure rejects a start before the current month."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{4}-[0-9]{2}-01$", var.budget_start_date))
    error_message = "budget_start_date must be the first day of a month, YYYY-MM-01."
  }
}
