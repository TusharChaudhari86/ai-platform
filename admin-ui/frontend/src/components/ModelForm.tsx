"use client";
import { useState, type FormEvent } from "react";

import { CheckboxGroup } from "@/components/CheckboxGroup";
import { Field, inputClass } from "@/components/Field";
import { FormActions, type FormProps } from "@/components/FormActions";
import type { Model } from "@/lib/types";
import { NAME } from "@/lib/validation";

interface ModelFormProps extends FormProps<Model> {
  groups: string[];
}

export function ModelForm({ name, value, busy, onSave, onCancel, groups }: ModelFormProps) {
  const [key, setKey] = useState(name ?? "");
  const [selected, setSelected] = useState(value?.groups ?? []);
  const nameError = NAME.test(key) ? null : "Use the Azure OpenAI deployment name.";

  const submit = (event: FormEvent) => {
    event.preventDefault();
    if (!nameError) onSave(key, { groups: selected });
  };

  return (
    <form onSubmit={submit} aria-label="Model">
      <Field label="Deployment name" error={key ? nameError : null} hint="Must be a deployment Terraform procured (data.tfvars).">
        <input className={inputClass} value={key} disabled={name !== null} onChange={(e) => setKey(e.target.value)} />
      </Field>
      <CheckboxGroup label="Access groups that may call it" options={groups} selected={selected} onChange={setSelected} />
      <FormActions onCancel={onCancel} busy={busy || Boolean(nameError)} />
    </form>
  );
}
