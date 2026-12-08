variable "workspace_id" {
  description = "Log Analytics workspace resource ID the tables, functions and workbook belong to."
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
    condition     = toset(keys(var.tables)) == toset(["edge", "gateway", "evidence", "access_change", "pipeline"])
    error_message = "tables must have exactly the keys edge, gateway, evidence, access_change and pipeline."
  }
}

variable "retention_days" {
  description = "Interactive retention of the tables in days; null keeps the workspace's."
  type        = number
  default     = null

  validation {
    condition     = var.retention_days == null || (var.retention_days >= 4 && var.retention_days <= 730)
    error_message = "retention_days must be from 4 to 730, or null."
  }
}

variable "model_prices" {
  description = "Estimated USD per million tokens by model (logging plan L11). Empty: no cost columns."
  type = map(object({
    input_per_million        = number
    cached_input_per_million = number
    output_per_million       = number
  }))
  default = {}

  validation {
    condition     = alltrue([for m, p in var.model_prices : can(regex("^[A-Za-z0-9._-]{1,64}$", m)) && p.input_per_million >= 0 && p.cached_input_per_million >= 0 && p.output_per_million >= 0])
    error_message = "Model names are letters, digits, dot, dash and underscore; prices are not negative."
  }
}

variable "workbook" {
  description = "The usage dashboard (logging plan section 7): where it lives and its title. null: no workbook."
  type = object({
    resource_group_name = string
    location            = string
    display_name        = string
  })
  default = null
}

variable "tags" {
  description = "Tags for the workbook."
  type        = map(string)
  default     = {}
}
