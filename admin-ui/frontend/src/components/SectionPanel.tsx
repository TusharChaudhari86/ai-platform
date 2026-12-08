"use client";
import { useState, type ReactNode } from "react";

import { EntryList } from "@/components/EntryList";
import type { FormProps } from "@/components/FormActions";

interface SectionPanelProps<T> {
  title: string;
  help: string;
  items: Record<string, T>;
  summarize: (item: T) => string;
  renderForm: (props: FormProps<T>) => ReactNode;
  onSave: (name: string, value: T) => Promise<boolean>;
  onDelete: (name: string) => Promise<boolean>;
}

// undefined: no form open; null: adding a new entry; string: editing that entry.
type Editing = string | null | undefined;

export function SectionPanel<T>({ title, help, items, summarize, renderForm, onSave, onDelete }: SectionPanelProps<T>) {
  const [editing, setEditing] = useState<Editing>(undefined);
  const [busy, setBusy] = useState(false);
  const entries = Object.entries(items).map(([key, item]): [string, string] => [key, summarize(item)]);

  const save = async (name: string, value: T) => {
    setBusy(true);
    const ok = await onSave(name, value);
    setBusy(false);
    if (ok) setEditing(undefined);
  };

  const remove = async (name: string) => {
    if (window.confirm(`Remove ${name} from the config? Nothing changes in Azure until you plan and apply.`)) {
      await onDelete(name);
    }
  };

  return (
    <section>
      <div className="mb-2 flex items-center justify-between">
        <h2 className="text-lg font-semibold">{title}</h2>
        {editing === undefined ? (
          <button type="button" className="rounded bg-slate-800 px-3 py-1 text-sm text-white" onClick={() => setEditing(null)}>
            Add
          </button>
        ) : null}
      </div>
      <p className="mb-3 text-sm text-slate-600">{help}</p>
      {editing !== undefined ? (
        <div className="mb-4 rounded border border-blue-200 bg-blue-50 p-4">
          {renderForm({
            name: editing,
            value: editing === null ? null : (items[editing] ?? null),
            busy,
            onSave: (name, value) => void save(name, value),
            onCancel: () => setEditing(undefined),
          })}
        </div>
      ) : null}
      <EntryList entries={entries} onEdit={setEditing} onDelete={(name) => void remove(name)} />
    </section>
  );
}
