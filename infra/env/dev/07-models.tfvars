# Cheapest model family (nano), cheapest deployment type (GlobalStandard: pay
# per token, may be processed in any Azure region), smallest capacity
# (1 = 1,000 tokens per minute). Nothing is billed while idle.
model_deployments = {
  "gpt-5.4-nano" = {
    model_name    = "gpt-5.4-nano"
    model_version = "2026-03-17"
    sku_name      = "GlobalStandard"
    capacity      = 1
  }
}

# Your public IP, so you can call the model from the laptop to test. Same IP as
# 01-foundation.tfvars; update both when it changes.
openai_allowed_ips = ["198.51.100.12"]
