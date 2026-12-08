// Calls to the local admin API. Same origin; the session cookie is sent automatically.
import type { Config, Plan, PlanChange, Section } from "@/lib/types";

export class ApiError extends Error {
  constructor(
    message: string,
    readonly status: number,
  ) {
    super(message);
  }
}

function describe(body: unknown, status: number): string {
  if (body && typeof body === "object") {
    const record = body as Record<string, unknown>;
    if (typeof record.error === "string") return record.error;
    if (typeof record.detail === "string") return record.detail;
    if (Array.isArray(record.detail)) {
      return record.detail.map((d) => (d as { msg?: string }).msg ?? "invalid").join("; ");
    }
  }
  return `Request failed (${status})`;
}

async function call<T>(method: string, path: string, body?: unknown): Promise<T> {
  const response = await fetch(path, {
    method,
    credentials: "same-origin",
    headers: body === undefined ? undefined : { "Content-Type": "application/json" },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const data: unknown = await response.json().catch(() => null);
  if (!response.ok) throw new ApiError(describe(data, response.status), response.status);
  return data as T;
}

export const api = {
  config: () => call<Config>("GET", "/api/config"),
  save: (section: Section, name: string, item: unknown) =>
    call<{ saved: string }>("PUT", `/api/config/${section}/${encodeURIComponent(name)}`, item),
  remove: (section: Section, name: string) =>
    call<{ deleted: string }>("DELETE", `/api/config/${section}/${encodeURIComponent(name)}`),
  plan: () => call<Plan>("POST", "/api/plan"),
  requestApproval: (fingerprint: string) => call<unknown>("POST", `/api/requests/${fingerprint}`),
  approve: (fingerprint: string) => call<unknown>("POST", `/api/requests/${fingerprint}/approve`),
  apply: (fingerprint: string, confirmDeletes: boolean) =>
    call<{ applied: PlanChange[] }>("POST", "/api/apply", { fingerprint, confirm_deletes: confirmDeletes }),
};
