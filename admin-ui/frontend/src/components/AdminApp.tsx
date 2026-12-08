"use client";
import { useCallback, useEffect, useState } from "react";

import { ErrorBanner } from "@/components/ErrorBanner";
import { PlanPanel } from "@/components/PlanPanel";
import { PlatformPanel } from "@/components/PlatformPanel";
import { SectionPanels } from "@/components/SectionPanels";
import { api } from "@/lib/api";
import type { Config, Section } from "@/lib/types";

const TABS = ["groups", "mcp_servers", "models", "apps", "platform", "plan"] as const;
type Tab = (typeof TABS)[number];
const LABELS: Record<Tab, string> = {
  groups: "Access groups",
  mcp_servers: "MCP servers",
  models: "Models",
  apps: "Applications",
  platform: "Platform",
  plan: "Plan & apply",
};

function message(error: unknown): string {
  return error instanceof Error ? error.message : "Unexpected error";
}

export function AdminApp() {
  const [config, setConfig] = useState<Config | null>(null);
  const [tab, setTab] = useState<Tab>("groups");
  const [error, setError] = useState<string | null>(null);
  const [version, setVersion] = useState(0);
  const load = useCallback(() => setVersion((v) => v + 1), []);

  useEffect(() => {
    let active = true;
    api.config().then(
      (loaded) => active && setConfig(loaded),
      (e: unknown) => active && setError(message(e)),
    );
    return () => {
      active = false;
    };
  }, [version]);

  const save = async (section: Section, name: string, value: unknown): Promise<boolean> => {
    try {
      await api.save(section, name, value);
      load();
      return true;
    } catch (e: unknown) {
      setError(message(e));
      return false;
    }
  };

  const remove = async (section: Section, name: string): Promise<boolean> => {
    try {
      await api.remove(section, name);
      load();
      return true;
    } catch (e: unknown) {
      setError(message(e));
      return false;
    }
  };

  return (
    <main className="mx-auto max-w-5xl p-6">
      <header className="mb-4 flex items-baseline justify-between">
        <h1 className="text-2xl font-bold">AI platform admin</h1>
        {config ? <span className="rounded bg-slate-100 px-2 py-1 font-mono text-sm">{config.environment}</span> : null}
      </header>
      <ErrorBanner message={error} onClose={() => setError(null)} />
      <nav className="mb-4 flex flex-wrap gap-1 border-b border-slate-200" aria-label="Sections">
        {TABS.map((t) => (
          <button key={t} type="button" onClick={() => setTab(t)} className={`px-3 py-2 text-sm ${t === tab ? "border-b-2 border-blue-700 font-semibold" : "text-slate-600"}`}>
            {LABELS[t]}
          </button>
        ))}
      </nav>
      {!config ? <p className="text-sm text-slate-600">Loading…</p> : null}
      {config && tab === "platform" ? <PlatformPanel platform={config.platform} /> : null}
      {config && tab === "plan" ? (
        <PlanPanel approvalsRequired={config.platform.approvals.require_distinct_approver} onError={setError} onApplied={load} />
      ) : null}
      {config && tab !== "platform" && tab !== "plan" ? <SectionPanels section={tab} config={config} onSave={save} onDelete={remove} /> : null}
    </main>
  );
}
