locals {
  apim_common = {
    api_management_name = var.apim.name
    resource_group_name = var.apim.resource_group_name
  }

  base_path        = var.path_prefix == "" ? "ai" : "${var.path_prefix}/ai"
  fragment_id      = "${var.name_prefix}-auth"
  kill_switch_name = "${var.name_prefix}-kill-switch"
  kill_list_name   = "${var.name_prefix}-kill-list"
}

# Operators flip these during an incident; Terraform creates them and then leaves
# their values alone (plan D13).
resource "azurerm_api_management_named_value" "kill" {
  for_each = {
    (local.kill_switch_name) = "off"
    (local.kill_list_name)   = "none"
  }

  name                = each.key
  display_name        = each.key
  api_management_name = var.apim.name
  resource_group_name = var.apim.resource_group_name
  value               = each.value

  lifecycle {
    ignore_changes = [value]
  }
}

resource "azurerm_api_management_policy_fragment" "auth" {
  api_management_id = var.apim.id
  name              = local.fragment_id
  description       = "Validates the Entra token and evaluates the kill switch for ${var.name_prefix}."
  format            = "rawxml"
  value = templatefile("${path.module}/policies/auth-fragment.xml.tftpl", {
    tenant_id        = var.tenant_id
    audiences        = var.audiences
    kill_switch_name = local.kill_switch_name
    kill_list_name   = local.kill_list_name
  })

  depends_on = [azurerm_api_management_named_value.kill]
}
