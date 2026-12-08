import type { PlanChange } from "@/lib/types";

const COLOURS: Record<string, string> = {
  create: "text-green-800",
  update: "text-amber-800",
  disable: "text-amber-800",
  delete: "bg-red-50 text-red-800 font-semibold",
};

interface ChangeTableProps {
  changes: PlanChange[];
}

export function ChangeTable({ changes }: ChangeTableProps) {
  if (changes.length === 0) return <p className="text-sm text-slate-600">No changes: Entra and APIM match the config.</p>;
  return (
    <table className="w-full border-collapse text-left text-sm">
      <thead>
        <tr className="border-b border-slate-300 text-slate-600">
          <th className="py-1 pr-3">Action</th>
          <th className="py-1 pr-3">Kind</th>
          <th className="py-1 pr-3">Target</th>
          <th className="py-1">Detail</th>
        </tr>
      </thead>
      <tbody>
        {changes.map((change, index) => (
          <tr key={`${change.kind}-${change.target}-${index}`} className={`border-b border-slate-100 ${COLOURS[change.action] ?? ""}`}>
            <td className="py-1 pr-3">{change.action}</td>
            <td className="py-1 pr-3 font-mono text-xs">{change.kind}</td>
            <td className="py-1 pr-3 font-mono text-xs">{change.target}</td>
            <td className="py-1 text-xs">{change.detail}</td>
          </tr>
        ))}
      </tbody>
    </table>
  );
}
