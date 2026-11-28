output "region_code" {
  description = "Short code of the location."
  value       = local.rc
}

output "zone" {
  description = "Names of zone-scoped resources in this location."
  value       = local.zone_names
}

output "env" {
  description = "Names of environment-scoped resources in this location. Empty when no environment is given."
  value       = var.environment == null ? {} : local.env_names

  precondition {
    condition     = var.environment == null || (length(local.env_names.key_vault) <= 24 && length(local.env_names.audit_storage) <= 24)
    error_message = "Key Vault or audit storage name exceeds 24 characters; shorten prefix or unique_suffix."
  }
}
