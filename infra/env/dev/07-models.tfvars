# Cheapest chat model this subscription has quota for: gpt-5-mini on
# GlobalStandard (pay per token, may be processed in any Azure region),
# smallest capacity (1 = 1,000 tokens per minute). Nothing is billed while idle.
# gpt-5.4-nano would be cheaper but the subscription has 0 quota for it; check
# with: az cognitiveservices usage list -l eastus -o table
model_deployments = {
  "gpt-5-mini" = {
    model_name    = "gpt-5-mini"
    model_version = "2025-08-07"
    sku_name      = "GlobalStandard"
    capacity      = 1
  }
}

# Your public IP, so you can call the model from the laptop to test. Same IP as
# 01-foundation.tfvars; update both when it changes.
openai_allowed_ips = ["198.51.100.11"]

# APIM calls the model through its subnet's Cognitive Services service endpoint.
openai_allowed_subnets = ["apim"]
