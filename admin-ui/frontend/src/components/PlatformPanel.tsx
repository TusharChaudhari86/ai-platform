import type { Platform } from "@/lib/types";

interface PlatformPanelProps {
  platform: Platform;
}

export function PlatformPanel({ platform }: PlatformPanelProps) {
  const rows: [string, string][] = [
    ["Owners", platform.owners.join(", ")],
    ["Approved MCP backends", platform.approved_mcp_backends.join(", ") || "none"],
    ["LLM tokens per minute", String(platform.apim.llm_tokens_per_minute)],
    ["MCP calls per minute", String(platform.apim.mcp_calls_per_minute)],
    ["Token trace", String(platform.apim.token_trace)],
    ["Log user UPN / client IP", `${platform.apim.log_user_upn} / ${platform.apim.log_client_ip}`],
    ["Two-step approval", String(platform.approvals.require_distinct_approver)],
  ];
  return (
    <section>
      <h2 className="mb-2 text-lg font-semibold">Platform (read-only)</h2>
      <p className="mb-3 text-sm text-slate-600">Base settings come from config/&lt;env&gt;/platform.yaml, edited by hand and reviewed. The backend allowlist cannot be widened here.</p>
      <dl className="grid grid-cols-[max-content_1fr] gap-x-6 gap-y-1 text-sm">
        {rows.map(([label, value]) => (
          <div key={label} className="contents">
            <dt className="text-slate-600">{label}</dt>
            <dd className="font-mono text-xs">{value}</dd>
          </div>
        ))}
      </dl>
    </section>
  );
}
