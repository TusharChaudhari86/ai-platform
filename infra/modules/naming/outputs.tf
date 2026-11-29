output "zone" {
  description = "Trust zone: nonprod for dev and uat, prod for prod."
  value       = local.zone
}

output "region_code" {
  description = "Short region code used in names."
  value       = local.rc
}

output "names" {
  description = "Resource names for this environment and location."
  value       = local.names

  # Storage account names: 3 to 24 lowercase letters and digits, globally unique.
  precondition {
    condition     = length(local.names.state_storage) <= 24
    error_message = "State storage name ${local.names.state_storage} is over 24 characters; shorten prefix or unique_suffix."
  }

  precondition {
    condition     = length(local.names.evidence_storage) <= 24
    error_message = "Evidence storage name ${local.names.evidence_storage} is over 24 characters; shorten prefix or unique_suffix."
  }

  precondition {
    condition     = length(local.names.key_vault) <= 24
    error_message = "Key Vault name ${local.names.key_vault} is over 24 characters; shorten prefix or unique_suffix."
  }
}
