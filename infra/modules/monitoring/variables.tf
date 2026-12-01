variable "log_analytics_workspace_id" {
  description = "Workspace that receives the logs."
  type        = string
}

variable "diagnostic_setting_name" {
  description = "Name given to every diagnostic setting."
  type        = string
}

variable "diagnostics" {
  description = "Resources that send logs to the workspace, by key. An empty category list sends nothing for that resource."
  type = map(object({
    target_resource_id = string
    log_categories     = list(string)
  }))
  default = {}
}

variable "alerts" {
  description = "Metric alerts by key. dimension narrows the metric, for example to 5XX responses."
  type = map(object({
    scope            = string
    description      = string
    metric_namespace = string
    metric_name      = string
    aggregation      = string
    threshold        = number
    window_size      = optional(string, "PT5M")
    dimension = optional(object({
      name   = string
      values = list(string)
    }))
  }))
  default = {}
}

variable "alert_name_format" {
  description = "Format string for alert names with one %s for the alert key without hyphens."
  type        = string
  default     = "alert-%s"
}

variable "alert_resource_group_name" {
  description = "Resource group the alert rules live in. Required when alerts are given."
  type        = string
  default     = null
}

variable "action_group_id" {
  description = "Action group alerts notify. Required when alerts are given."
  type        = string
  default     = null
}

variable "tags" {
  description = "Tags for alert rules."
  type        = map(string)
  default     = {}
}
