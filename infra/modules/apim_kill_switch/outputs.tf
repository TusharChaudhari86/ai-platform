output "named_values" {
  description = "Names of the kill-switch named values, for policies to reference."
  value = {
    global    = azurerm_api_management_named_value.global.display_name
    blocklist = azurerm_api_management_named_value.blocklist.display_name
  }
}
