# Compliance sets and clears legal holds; Terraform never does (plan §9.2).
# A custom role keeps that right narrow. It is created and assigned here because
# apply-infra may not create role definitions or assign roles to groups.
resource "azurerm_role_definition" "legal_hold" {
  name        = "AI Platform Evidence Legal Hold (${local.zone})"
  scope       = local.subscription_scope
  description = "Set and clear legal holds on AI platform evidence containers."

  permissions {
    actions = [
      "Microsoft.Storage/storageAccounts/blobServices/containers/read",
      "Microsoft.Storage/storageAccounts/blobServices/containers/setLegalHold/action",
      "Microsoft.Storage/storageAccounts/blobServices/containers/clearLegalHold/action",
    ]
  }

  assignable_scopes = [local.subscription_scope]
}

resource "azurerm_role_assignment" "legal_hold" {
  for_each = { for key, rg in local.resource_groups : key => rg if rg.purpose == "core" }

  scope              = azurerm_resource_group.this[each.key].id
  role_definition_id = azurerm_role_definition.legal_hold.role_definition_resource_id
  principal_id       = var.compliance_group_object_id
  principal_type     = "Group"
}
