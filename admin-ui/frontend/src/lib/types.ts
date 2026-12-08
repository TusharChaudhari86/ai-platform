// Shapes of the local admin API (admin_ui/web.py). Mirrors admin_ui/config.py.

export interface Group {
  description: string;
  members: string[];
}

export interface McpServer {
  backend: string;
  groups: string[];
}

export interface Model {
  groups: string[];
}

export interface App {
  name: string;
  owner: string;
  description: string;
  create_registration: boolean;
  client_id: string | null;
  llm_models: string[];
  mcp_servers: string[];
  sso_redirect_uris: string[];
  sso_groups: string[];
}

export interface Access {
  groups: Record<string, Group>;
  mcp_servers: Record<string, McpServer>;
  models: Record<string, Model>;
  apps: Record<string, App>;
  retired_roles: string[];
}

export interface Platform {
  owners: string[];
  approved_mcp_backends: string[];
  apim: {
    llm_tokens_per_minute: number;
    mcp_calls_per_minute: number;
    token_trace: boolean;
    log_user_upn: boolean;
    log_client_ip: boolean;
  };
  approvals: { require_distinct_approver: boolean };
}

export interface Config {
  environment: string;
  platform: Platform;
  access: Access;
}

export type Action = "create" | "update" | "delete" | "disable";

export interface PlanChange {
  kind: string;
  target: string;
  action: Action;
  detail: string;
}

export interface Plan {
  fingerprint: string;
  changes: PlanChange[];
}

export type Section = "groups" | "mcp_servers" | "models" | "apps";
