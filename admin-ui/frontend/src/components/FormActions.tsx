interface FormActionsProps {
  onCancel: () => void;
  busy: boolean;
}

export function FormActions({ onCancel, busy }: FormActionsProps) {
  return (
    <div className="flex gap-2">
      <button type="submit" disabled={busy} className="rounded bg-blue-700 px-3 py-1 text-sm text-white disabled:opacity-50">
        Save to config
      </button>
      <button type="button" onClick={onCancel} className="rounded border border-slate-300 px-3 py-1 text-sm">
        Cancel
      </button>
    </div>
  );
}

export interface FormProps<T> {
  name: string | null; // null: a new entry
  value: T | null;
  busy: boolean;
  onSave: (name: string, value: T) => void;
  onCancel: () => void;
}
