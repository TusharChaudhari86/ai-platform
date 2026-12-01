# Kill switch (plan D13): two named values every platform API policy checks first.
# Operators flip them in an emergency; Terraform creates them and then never
# changes their values.
resource "azurerm_api_management_named_value" "global" {
  name                = "kill-switch-global"
  display_name        = "kill-switch-global"
  api_management_name = var.api_management_name
  resource_group_name = var.resource_group_name
  value               = "false"

  lifecycle {
    ignore_changes = [value]
  }
}

resource "azurerm_api_management_named_value" "blocklist" {
  name                = "kill-switch-blocklist"
  display_name        = "kill-switch-blocklist"
  api_management_name = var.api_management_name
  resource_group_name = var.resource_group_name
  value               = "none"

  lifecycle {
    ignore_changes = [value]
  }
}
