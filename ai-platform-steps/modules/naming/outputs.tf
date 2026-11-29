output "zone" {
  description = "Names shared by the whole trust zone."
  value       = local.zone
}

output "env" {
  description = "Names for one environment. Requires var.environment."
  value       = local.env_scoped

  precondition {
    condition     = var.environment != null
    error_message = "Set environment to get environment-scoped names."
  }

  # Azure limits: Key Vault 3-24 characters, storage 3-24 lowercase letters and digits.
  precondition {
    condition     = length(local.env_scoped.key_vault) <= 24 && length(local.env_scoped.audit_storage) <= 24
    error_message = "Key Vault or storage name is over 24 characters; shorten prefix or unique_suffix."
  }
}

output "region_code" {
  description = "Short region code used in names."
  value       = local.rc
}
