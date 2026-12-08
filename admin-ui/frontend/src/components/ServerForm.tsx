"use client";
import { useState, type FormEvent } from "react";

import { CheckboxGroup } from "@/components/CheckboxGroup";
import { Field, inputClass } from "@/components/Field";
import { FormActions, type FormProps } from "@/components/FormActions";
import type { McpServer } from "@/lib/types";
import { backendError, GATEWAY, NAME } from "@/lib/validation";

interface ServerFormProps extends FormProps<McpServer> {
  groups: string[];
  approvedBackends: string[];
}

export function ServerForm({ name, value, busy, onSave, onCancel, groups, approvedBackends }: ServerFormProps) {
  const [key, setKey] = useState(name ?? "");
  const [backend, setBackend] = useState(value?.backend ?? GATEWAY);
  const [selected, setSelected] = useState(value?.groups ?? []);
  const nameError = NAME.test(key) ? null : "1-64 characters: letters, digits, dot, dash, underscore.";
  const routeError = backendError(backend, approvedBackends);

  const submit = (event: FormEvent) => {
    event.preventDefault();
    if (!nameError && !routeError) onSave(key, { backend, groups: selected });
  };

  return (
    <form onSubmit={submit} aria-label="MCP server">
      <Field label="Server name (route /ai/mcp/<name>)" error={key ? nameError : null}>
        <input className={inputClass} value={key} disabled={name !== null} onChange={(e) => setKey(e.target.value)} />
      </Field>
      <Field
        label="Backend"
        error={routeError}
        hint="mcp-gateway also needs the server's url and secretName in the mcp-gateway Helm values."
      >
        <select className={inputClass} value={backend} onChange={(e) => setBackend(e.target.value)}>
          {[GATEWAY, ...approvedBackends].map((option) => (
            <option key={option} value={option}>
              {option}
            </option>
          ))}
        </select>
      </Field>
      <CheckboxGroup label="Access groups that may call it" options={groups} selected={selected} onChange={setSelected} />
      <FormActions onCancel={onCancel} busy={busy || Boolean(nameError || routeError)} />
    </form>
  );
}
