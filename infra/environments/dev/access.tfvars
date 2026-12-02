# Access groups (RES): each key becomes the Entra security group
# RES-AIPLAT-DEV-<KEY> and grants its members what is listed. Members are added
# and removed by the access request process (stacks/env/identity/grant-access.py
# in DEV), never by Terraform.
# What the platform offers. Each entry becomes an app role on the platform API
# (for example LLM.Invoke.gpt-5-mini, MCP.Invoke.echo) that onboarding manifests can ask for.
platform_resources = {
  llm_models  = ["gpt-5-mini"]
  mcp_servers = ["echo", "platform-tools"]
}

res_groups = {
  LLM = {
    description = "Chat models of the AI platform."
    llm_models  = ["gpt-5-mini"]
  }
  MCP = {
    description = "MCP servers of the AI platform."
    mcp_servers = ["echo", "platform-tools"]
  }
  SSO = {
    description = "Sign-in to the AI platform's SSO frontends."
    sso_apps    = ["ai-platform-poc"]
  }
}
