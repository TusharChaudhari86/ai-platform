variable "prefix" {
  description = "Short prefix at the start of every name."
  type        = string
  default     = "aiplat"

  validation {
    condition     = can(regex("^[a-z][a-z0-9]{1,9}$", var.prefix))
    error_message = "prefix must be 2 to 10 lowercase letters or digits, starting with a letter."
  }
}

variable "zone" {
  description = "Trust zone (plan D5): nonprod holds dev and uat, prod holds prod."
  type        = string

  validation {
    condition     = contains(["nonprod", "prod"], var.zone)
    error_message = "zone must be nonprod or prod."
  }
}

variable "environment" {
  description = "Environment for environment-scoped names. Null when only zone names are needed."
  type        = string
  default     = null

  validation {
    condition     = var.environment == null || contains(["dev", "uat", "prod"], coalesce(var.environment, "-"))
    error_message = "environment must be dev, uat or prod."
  }
}

variable "location" {
  description = "Azure location, for example eastus."
  type        = string
}

variable "region_codes" {
  description = "Short code per Azure location, used inside names."
  type        = map(string)
  default = {
    eastus = "eus"
    westus = "wus"
  }
}

variable "unique_suffix" {
  description = "Short organisation code that makes globally unique names unique (Key Vault, storage, Event Hubs)."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]{2,6}$", var.unique_suffix))
    error_message = "unique_suffix must be 2 to 6 lowercase letters or digits."
  }
}
