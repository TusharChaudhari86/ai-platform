variable "workload" {
  description = "Workload name at the start of every name, after the type abbreviation."
  type        = string
  default     = "aiplat"

  validation {
    condition     = can(regex("^[a-z][a-z0-9]{1,9}$", var.workload))
    error_message = "workload must be 2 to 10 lowercase letters or digits, starting with a letter."
  }
}

variable "zone" {
  description = "Trust zone: nonprod or prod (plan D5)."
  type        = string

  validation {
    condition     = contains(keys(var.zone_environments), var.zone)
    error_message = "zone must be one of the keys of zone_environments."
  }
}

variable "environment" {
  description = "dev, uat or prod. null for zone-scoped callers, which then get no environment names."
  type        = string
  default     = null

  validation {
    condition     = var.environment == null || contains(lookup(var.zone_environments, var.zone, []), coalesce(var.environment, "-"))
    error_message = "environment does not belong to this zone (see zone_environments)."
  }
}

variable "zone_environments" {
  description = "Which environments each zone holds."
  type        = map(list(string))
  default = {
    nonprod = ["dev", "uat"]
    prod    = ["prod"]
  }
}

variable "location" {
  description = "Azure location, for example eastus."
  type        = string

  validation {
    condition     = contains(keys(var.region_codes), var.location)
    error_message = "location has no entry in region_codes."
  }
}

variable "region_codes" {
  description = "Short code per Azure location."
  type        = map(string)
  default = {
    eastus  = "eus"
    eastus2 = "eus2"
    westus  = "wus"
    westus3 = "wus3"
  }
}

variable "subscription_id" {
  description = "Subscription the names live in; used to build resource IDs."
  type        = string
}

variable "unique_token" {
  description = "Appended to globally unique names only, when a name is already taken. Empty by default."
  type        = string
  default     = ""

  validation {
    condition     = can(regex("^[a-z0-9]{0,4}$", var.unique_token))
    error_message = "unique_token must be up to 4 lowercase letters or digits."
  }
}
