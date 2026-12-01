output "zone" {
  description = "Names of zone-scoped resources."
  value       = local.zone_names

  # Storage account and registry: lowercase letters and digits, storage at most 24.
  precondition {
    condition     = length(local.zone_names.state_storage) <= 24
    error_message = "State storage name ${local.zone_names.state_storage} is over 24 characters."
  }
}

output "env" {
  description = "Names of environment-scoped resources; null when no environment is given."
  value       = var.environment == null ? null : local.env_names

  precondition {
    condition     = var.environment == null || length(local.env_names.evidence_storage) <= 24
    error_message = "Evidence storage name ${local.env_names.evidence_storage} is over 24 characters."
  }

  precondition {
    condition     = var.environment == null || length(local.env_names.key_vault) <= 24
    error_message = "Key Vault name ${local.env_names.key_vault} is over 24 characters."
  }
}

output "ids" {
  description = "Resource IDs built from the names: ids.zone always, ids.env when an environment is given."
  value = {
    zone = local.zone_ids
    env  = var.environment == null ? null : local.env_ids
  }
}

output "region_code" {
  description = "Short region code used in names."
  value       = local.r
}
