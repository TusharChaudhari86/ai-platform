# Access groups (RES): one Entra security group per key, granting its members
# the models, MCP servers and SSO frontends listed for it. Terraform owns the
# groups and what they grant; the access request process owns membership, so
# `members` is never set here.
#
# create = true (identity stack) creates the groups; create = false (stacks
# that enforce access) looks them up by name and fails if one is missing.
locals {
  grant_text = {
    for key, g in var.groups : key => join(" ", compact([
      g.description,
      length(g.llm_models) > 0 ? "Grants LLM models: ${join(", ", g.llm_models)}." : "",
      length(g.mcp_servers) > 0 ? "Grants MCP servers: ${join(", ", g.mcp_servers)}." : "",
      length(g.sso_apps) > 0 ? "Grants SSO apps: ${join(", ", g.sso_apps)}." : "",
    ]))
  }
}

resource "azuread_group" "this" {
  for_each = var.create ? var.groups : {}

  display_name            = "${var.name_prefix}-${each.key}"
  description             = local.grant_text[each.key]
  security_enabled        = true
  prevent_duplicate_names = true
  owners                  = var.owner_object_ids
}

data "azuread_group" "this" {
  for_each = var.create ? {} : var.groups

  display_name     = "${var.name_prefix}-${each.key}"
  security_enabled = true
}

locals {
  group_ids = merge(
    { for key, g in azuread_group.this : key => g.object_id },
    { for key, g in data.azuread_group.this : key => g.object_id },
  )
}
