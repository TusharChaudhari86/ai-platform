interface ErrorBannerProps {
  message: string | null;
  onClose: () => void;
}

export function ErrorBanner({ message, onClose }: ErrorBannerProps) {
  if (!message) return null;
  return (
    <div role="alert" className="mb-4 flex items-start justify-between rounded border border-red-300 bg-red-50 p-3 text-sm text-red-800">
      <span className="whitespace-pre-wrap">{message}</span>
      <button type="button" onClick={onClose} className="ml-4 font-semibold" aria-label="Dismiss error">
        ×
      </button>
    </div>
  );
}
