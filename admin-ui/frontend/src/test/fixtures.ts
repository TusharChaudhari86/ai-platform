import type { Config, Plan } from "@/lib/types";

export const config: Config = {
  environment: "dev",
  platform: {
    owners: ["00000000-0000-0000-0000-0000000000a1"],
    approved_mcp_backends: ["http://10.20.0.250"],
    apim: { llm_tokens_per_minute: 1000, mcp_calls_per_minute: 60, token_trace: true, log_user_upn: true, log_client_ip: true },
    approvals: { require_distinct_approver: false },
  },
  access: {
    groups: { MCP: { description: "MCP servers.", members: ["jdoe@contoso.example"] } },
    mcp_servers: { echo: { backend: "http://10.20.0.250", groups: ["MCP"] } },
    models: {},
    apps: {},
    retired_roles: [],
  },
};

export const planWithDelete: Plan = {
  fingerprint: "f".repeat(64),
  changes: [
    { kind: "apim_route", target: "apis/mcp-echo", action: "delete", detail: "MCP server removed" },
    { kind: "group", target: "RES-AIPLAT-DEV-MCP", action: "update", detail: "description" },
  ],
};

export function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
}
