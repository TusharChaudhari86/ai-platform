interface EntryListProps {
  entries: [string, string][];
  onEdit: (key: string) => void;
  onDelete: (key: string) => void;
}

export function EntryList({ entries, onEdit, onDelete }: EntryListProps) {
  if (entries.length === 0) return <p className="text-sm text-slate-500">Nothing configured.</p>;
  return (
    <ul className="divide-y divide-slate-200 rounded border border-slate-200">
      {entries.map(([key, summary]) => (
        <li key={key} className="flex items-center justify-between px-3 py-2 text-sm">
          <div>
            <span className="font-mono font-semibold">{key}</span>
            <span className="ml-3 text-slate-600">{summary}</span>
          </div>
          <div className="flex gap-2">
            <button type="button" className="text-blue-700 hover:underline" onClick={() => onEdit(key)}>
              Edit
            </button>
            <button type="button" className="text-red-700 hover:underline" onClick={() => onDelete(key)}>
              Remove
            </button>
          </div>
        </li>
      ))}
    </ul>
  );
}
