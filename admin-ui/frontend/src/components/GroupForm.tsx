"use client";
import { useState, type FormEvent } from "react";

import { Field, inputClass } from "@/components/Field";
import { FormActions, type FormProps } from "@/components/FormActions";
import type { Group } from "@/lib/types";
import { GROUP_KEY, isMember, splitList } from "@/lib/validation";

export function GroupForm({ name, value, busy, onSave, onCancel }: FormProps<Group>) {
  const [key, setKey] = useState(name ?? "");
  const [description, setDescription] = useState(value?.description ?? "");
  const [members, setMembers] = useState((value?.members ?? []).join("\n"));
  const memberList = splitList(members);
  const badMembers = memberList.filter((m) => !isMember(m));
  const keyError = GROUP_KEY.test(key) ? null : "Upper case, 2-31 characters: letters, digits, dashes.";
  const valid = !keyError && description.trim() !== "" && badMembers.length === 0;

  const submit = (event: FormEvent) => {
    event.preventDefault();
    if (valid) onSave(key, { description: description.trim(), members: memberList });
  };

  return (
    <form onSubmit={submit} aria-label="Access group">
      <Field label="Key (group RES-AIPLAT-<ENV>-<KEY>)" error={key ? keyError : null}>
        <input className={inputClass} value={key} disabled={name !== null} onChange={(e) => setKey(e.target.value)} />
      </Field>
      <Field label="Description">
        <input className={inputClass} value={description} onChange={(e) => setDescription(e.target.value)} />
      </Field>
      <Field
        label="Members (user principal names or object IDs)"
        error={badMembers.length ? `Not a UPN or object ID: ${badMembers.join(", ")}` : null}
        hint="One per line. Apply adds and removes members to match."
      >
        <textarea className={inputClass} rows={4} value={members} onChange={(e) => setMembers(e.target.value)} />
      </Field>
      <FormActions onCancel={onCancel} busy={busy || !valid} />
    </form>
  );
}
