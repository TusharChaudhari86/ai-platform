// The same rules as admin_ui/config.py, checked before a save so mistakes show at once.
export const NAME = /^[A-Za-z0-9._-]{1,64}$/;
export const GROUP_KEY = /^[A-Z][A-Z0-9-]{1,30}$/;
export const APP_KEY = /^[a-z][a-z0-9-]{1,63}$/;
export const APP_NAME = /^[a-z][a-z0-9-]{2,60}$/;
export const EMAIL = /^[A-Za-z0-9._%+#-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$/;
export const GUID = /^[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}$/;
export const GATEWAY = "mcp-gateway";

export function isMember(value: string): boolean {
  return EMAIL.test(value) || GUID.test(value);
}

export function isRedirect(value: string): boolean {
  return value.startsWith("https://") || /^http:\/\/localhost[:/]/.test(value);
}

export function backendError(backend: string, approved: string[]): string | null {
  if (backend === GATEWAY || approved.includes(backend)) return null;
  return `Backend must be ${GATEWAY} or one of: ${approved.join(", ") || "(none approved)"}`;
}

export function splitList(text: string): string[] {
  return text
    .split(/[\s,]+/)
    .map((item) => item.trim())
    .filter(Boolean);
}
