"use client";
import { useState, type FormEvent } from "react";

import { CheckboxGroup } from "@/components/CheckboxGroup";
import { Field, inputClass } from "@/components/Field";
import { FormActions, type FormProps } from "@/components/FormActions";
import type { App } from "@/lib/types";
import { APP_KEY, APP_NAME, EMAIL, GUID, isRedirect, splitList } from "@/lib/validation";

interface AppFormProps extends FormProps<App> {
  groups: string[];
  models: string[];
  servers: string[];
}

export function AppForm({ name, value, busy, onSave, onCancel, groups, models, servers }: AppFormProps) {
  const [key, setKey] = useState(name ?? "");
  const [app, setApp] = useState<App>(
    value ?? {
      name: "",
      owner: "",
      description: "",
      create_registration: true,
      client_id: null,
      llm_models: [],
      mcp_servers: [],
      sso_redirect_uris: [],
      sso_groups: [],
    },
  );
  const [redirects, setRedirects] = useState(app.sso_redirect_uris.join("\n"));
  const update = (change: Partial<App>) => setApp({ ...app, ...change });
  const redirectList = splitList(redirects);
  const errors = {
    key: APP_KEY.test(key) ? null : "Lower case letters, digits and dashes.",
    name: APP_NAME.test(app.name) ? null : "Lower case, 3-61 characters, starts with a letter.",
    owner: EMAIL.test(app.owner) ? null : "An e-mail address.",
    clientId: app.create_registration || GUID.test(app.client_id ?? "") ? null : "The app's client ID (a GUID).",
    redirects: redirectList.every(isRedirect) ? null : "https:// or http://localhost only.",
  };
  const valid = Object.values(errors).every((e) => e === null);
  const sso = redirectList.length > 0;

  const submit = (event: FormEvent) => {
    event.preventDefault();
    if (!valid) return;
    onSave(key, {
      ...app,
      client_id: app.create_registration ? null : app.client_id,
      sso_redirect_uris: redirectList,
      sso_groups: sso ? app.sso_groups : [],
    });
  };

  return (
    <form onSubmit={submit} aria-label="Application">
      <Field label="Key" error={key ? errors.key : null}>
        <input className={inputClass} value={key} disabled={name !== null} onChange={(e) => setKey(e.target.value)} />
      </Field>
      <Field label="Registration name" error={app.name ? errors.name : null}>
        <input className={inputClass} value={app.name} onChange={(e) => update({ name: e.target.value })} />
      </Field>
      <Field label="Owner e-mail" error={app.owner ? errors.owner : null}>
        <input className={inputClass} value={app.owner} onChange={(e) => update({ owner: e.target.value })} />
      </Field>
      <Field label="Description">
        <input className={inputClass} value={app.description} onChange={(e) => update({ description: e.target.value })} />
      </Field>
      <label className="mb-3 flex items-center gap-2 text-sm">
        <input
          type="checkbox"
          checked={app.create_registration}
          onChange={(e) => update({ create_registration: e.target.checked })}
        />
        The platform registers this app (otherwise give its client ID)
      </label>
      {app.create_registration ? null : (
        <Field label="Client ID" error={errors.clientId}>
          <input className={inputClass} value={app.client_id ?? ""} onChange={(e) => update({ client_id: e.target.value })} />
        </Field>
      )}
      <CheckboxGroup label="Models" options={models} selected={app.llm_models} onChange={(s) => update({ llm_models: s })} />
      <CheckboxGroup label="MCP servers" options={servers} selected={app.mcp_servers} onChange={(s) => update({ mcp_servers: s })} />
      <Field label="SSO redirect URIs (SSO frontends only)" error={errors.redirects} hint="One per line. Empty: a background app with app roles.">
        <textarea className={inputClass} rows={2} value={redirects} onChange={(e) => setRedirects(e.target.value)} />
      </Field>
      {sso ? (
        <CheckboxGroup label="Groups that may sign in" options={groups} selected={app.sso_groups} onChange={(s) => update({ sso_groups: s })} />
      ) : null}
      <FormActions onCancel={onCancel} busy={busy || !valid} />
    </form>
  );
}
