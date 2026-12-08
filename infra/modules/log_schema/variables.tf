variable "table_names" {
  description = "Custom table names by key (edge, gateway, evidence, access_change, pipeline), from the naming module."
  type        = map(string)

  validation {
    condition     = toset(keys(var.table_names)) == toset(["edge", "gateway", "evidence", "access_change", "pipeline"])
    error_message = "table_names must have exactly the keys edge, gateway, evidence, access_change and pipeline."
  }

  validation {
    condition     = alltrue([for name in values(var.table_names) : can(regex("^[A-Za-z][A-Za-z0-9_]{0,59}_CL$", name))])
    error_message = "Custom table names must end in _CL and hold only letters, digits and underscores."
  }
}
