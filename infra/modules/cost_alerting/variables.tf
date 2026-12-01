variable "action_group_name" {
  description = "Action group name."
  type        = string
}

variable "action_group_short_name" {
  description = "Short name shown in notifications, at most 12 characters."
  type        = string

  validation {
    condition     = length(var.action_group_short_name) >= 1 && length(var.action_group_short_name) <= 12
    error_message = "action_group_short_name must be 1 to 12 characters."
  }
}

variable "resource_group_name" {
  description = "Resource group the action group lives in."
  type        = string
}

variable "tags" {
  description = "Tags for the action group."
  type        = map(string)
  default     = {}
}

variable "alert_email" {
  description = "Mailbox for alerts and budget warnings."
  type        = string

  validation {
    condition     = can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", var.alert_email))
    error_message = "alert_email must be an email address."
  }
}

variable "budget_name" {
  description = "Budget name."
  type        = string
}

variable "subscription_id" {
  description = "Subscription the budget covers, as a GUID."
  type        = string
}

variable "monthly_budget" {
  description = "Monthly cost budget for the subscription, in its billing currency."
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
