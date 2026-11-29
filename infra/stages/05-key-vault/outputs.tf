output "key_vault" {
  description = "Key Vault name, ID and URI."
  value = {
    name = azurerm_key_vault.this.name
    id   = azurerm_key_vault.this.id
    uri  = azurerm_key_vault.this.vault_uri
  }
}
