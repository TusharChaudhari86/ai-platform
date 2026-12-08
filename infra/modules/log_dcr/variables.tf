variable "name" {
  description = "Data collection rule name."
  type        = string
}

variable "resource_group_name" {
  description = "Resource group the rule lives in."
  type        = string
}

variable "location" {
  description = "Azure location; must be the workspace's region."
  type        = string
}

variable "tags" {
  description = "Tags for the rule."
  type        = map(string)
  default     = {}
}

variable "workspace_id" {
  description = "Log Analytics workspace resource ID the tables are in."
  type        = string
}

variable "tables" {
  description = "Tables by key, as the log_schema module outputs them: name, stream and columns."
  type = map(object({
    name    = string
    stream  = string
    columns = list(object({ name = string, type = string }))
  }))

  validation {
    condition     = length(var.tables) > 0 && alltrue([for t in values(var.tables) : startswith(t.stream, "Custom-")])
    error_message = "At least one table; streams must start with Custom-."
  }
}
