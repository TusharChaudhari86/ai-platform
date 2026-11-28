variable "prefix" {
  description = "Short prefix in every resource name."
  type        = string
  default     = "aiplat"

  validation {
    condition     = can(regex("^[a-z][a-z0-9]{1,9}$", var.prefix))
    error_message = "prefix must be 2 to 10 lowercase letters or digits, starting with a letter."
  }
}

variable "zone" {
  description = "Trust zone: nonprod or prod."
  type        = string

  validation {
    condition     = contains(["nonprod", "prod"], var.zone)
    error_message = "zone must be nonprod or prod."
  }
}

variable "environment" {
  description = "Environment for environment-scoped names (dev, uat, prod). Null for zone-scoped callers."
  type        = string
  default     = null

  validation {
    condition     = var.environment == null || contains(["dev", "uat", "prod"], coalesce(var.environment, "x"))
    error_message = "environment must be dev, uat or prod."
  }
}

variable "location" {
  description = "Azure location."
  type        = string
}

variable "region_codes" {
  description = "Short region codes by Azure location."
  type        = map(string)
  default = {
    eastus  = "eus"
    westus  = "wus"
    westus3 = "wus3"
  }

  validation {
    condition     = length(var.region_codes) > 0
    error_message = "region_codes must not be empty."
  }
}

variable "unique_suffix" {
  description = "Suffix for globally unique names, for example an organisation code."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]{2,6}$", var.unique_suffix))
    error_message = "unique_suffix must be 2 to 6 lowercase letters or digits."
  }
}
