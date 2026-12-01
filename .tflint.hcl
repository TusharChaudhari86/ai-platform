# tflint configuration for every module and stack.
plugin "terraform" {
  enabled = true
  preset  = "recommended"
}

plugin "azurerm" {
  enabled = true
  version = "0.33.0"
  source  = "github.com/terraform-linters/tflint-ruleset-azurerm"
}

# prevent_destroy cannot be set from a variable, so a reusable module cannot
# turn it on for production only. The state account sets it inline
# (stacks/zone/bootstrap); production data is protected by purge protection,
# soft delete and immutability settings instead.
rule "azurerm_resources_missing_prevent_destroy" {
  enabled = false
}
