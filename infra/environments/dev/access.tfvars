# Access groups (RES): each key becomes the Entra security group
# RES-AIPLAT-DEV-<KEY> and grants its members what is listed. Members are added
# and removed by the access request process (stacks/env/identity/grant-access.py
# in DEV), never by Terraform.
res_groups = {
  LLM = {
    description = "Chat models of the AI platform."
    llm_models  = ["gpt-5-mini"]
  }
  MCP = {
    description = "MCP servers of the AI platform."
    mcp_servers = ["echo"]
  }
  SSO = {
    description = "Sign-in to the AI platform's SSO frontends."
    sso_apps    = ["ai-platform-poc"]
  }
}
