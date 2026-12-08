"use client";
import { useState } from "react";

import { ChangeTable } from "@/components/ChangeTable";
import { api } from "@/lib/api";
import type { Plan, PlanChange } from "@/lib/types";

interface PlanPanelProps {
  approvalsRequired: boolean;
  onError: (message: string) => void;
  onApplied: () => void;
}

export function PlanPanel({ approvalsRequired, onError, onApplied }: PlanPanelProps) {
  const [plan, setPlan] = useState<Plan | null>(null);
  const [confirmDeletes, setConfirmDeletes] = useState(false);
  const [busy, setBusy] = useState<string | null>(null);
  const [applied, setApplied] = useState<PlanChange[] | null>(null);
  const deletes = plan?.changes.filter((c) => c.action === "delete").length ?? 0;

  const run = async (label: string, work: () => Promise<void>) => {
    setBusy(label);
    try {
      await work();
    } catch (error: unknown) {
      onError(error instanceof Error ? error.message : "Unexpected error");
    } finally {
      setBusy(null);
    }
  };

  const makePlan = () =>
    run("Planning", async () => {
      setApplied(null);
      setConfirmDeletes(false);
      setPlan(await api.plan());
    });

  const apply = (current: Plan) =>
    run("Applying", async () => {
      const result = await api.apply(current.fingerprint, confirmDeletes);
      setApplied(result.applied);
      setPlan(null);
      onApplied();
    });

  return (
    <section>
      <div className="mb-3 flex items-center gap-3">
        <button type="button" className="rounded bg-slate-800 px-3 py-1 text-sm text-white disabled:opacity-50" disabled={busy !== null} onClick={() => void makePlan()}>
          Plan
        </button>
        {busy ? <span className="text-sm text-slate-600">{busy}…</span> : null}
      </div>
      {plan ? (
        <div>
          <p className="mb-2 text-sm">
            {plan.changes.length} change(s) · fingerprint <code className="text-xs">{plan.fingerprint.slice(0, 16)}</code>
          </p>
          <ChangeTable changes={plan.changes} />
          {deletes > 0 ? (
            <label className="mt-3 flex items-center gap-2 text-sm text-red-800">
              <input type="checkbox" checked={confirmDeletes} onChange={(e) => setConfirmDeletes(e.target.checked)} />
              I have read the {deletes} deletion(s) above and want them applied
            </label>
          ) : null}
          <div className="mt-3 flex gap-2">
            {approvalsRequired ? (
              <>
                <button type="button" className="rounded border border-slate-400 px-3 py-1 text-sm" disabled={busy !== null} onClick={() => void run("Requesting", async () => void (await api.requestApproval(plan.fingerprint)))}>
                  Request approval
                </button>
                <button type="button" className="rounded border border-slate-400 px-3 py-1 text-sm" disabled={busy !== null} onClick={() => void run("Approving", async () => void (await api.approve(plan.fingerprint)))}>
                  Approve
                </button>
              </>
            ) : null}
            <button type="button" className="rounded bg-red-700 px-3 py-1 text-sm text-white disabled:opacity-50" disabled={busy !== null || plan.changes.length === 0 || (deletes > 0 && !confirmDeletes)} onClick={() => void apply(plan)}>
              Apply
            </button>
          </div>
        </div>
      ) : null}
      {applied ? (
        <div className="mt-4">
          <p className="mb-2 text-sm text-green-800">Applied {applied.length} change(s). outputs.json is up to date.</p>
          <ChangeTable changes={applied} />
        </div>
      ) : null}
    </section>
  );
}
