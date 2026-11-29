variable "prefix" {
  description = "Short prefix at the start of every name."
  type        = string
  default     = "aiplat"

  validation {
    condition     = can(regex("^[a-z][a-z0-9]{1,9}$", var.prefix))
    error_message = "prefix must be 2 to 10 lowercase letters or digits, starting with a letter."
  }
}

variable "environment" {
  description = "dev, uat or prod. The trust zone follows from it (plan D5)."
  type        = string

  validation {
    condition     = contains(["dev", "uat", "prod"], var.environment)
    error_message = "environment must be dev, uat or prod."
  }
}

variable "location" {
  description = "Azure location, for example eastus. Must have a code in region_codes."
  type        = string

  validation {
    condition     = contains(keys(var.region_codes), var.location)
    error_message = "No region code for this location; add it to region_codes."
  }
}

variable "region_codes" {
  description = "Short code per Azure location, used inside names."
  type        = map(string)
  default = {
    eastus  = "eus"
    eastus2 = "eus2"
    westus  = "wus"
    westus3 = "wus3"
  }
}

variable "unique_suffix" {
  description = "2 to 6 character organisation code that makes globally unique names unique."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]{2,6}$", var.unique_suffix))
    error_message = "unique_suffix must be 2 to 6 lowercase letters or digits."
  }
}
