"use client";
import { AppForm } from "@/components/AppForm";
import { GroupForm } from "@/components/GroupForm";
import { ModelForm } from "@/components/ModelForm";
import { SectionPanel } from "@/components/SectionPanel";
import { ServerForm } from "@/components/ServerForm";
import type { Config, Section } from "@/lib/types";

interface SectionPanelsProps {
  section: Section;
  config: Config;
  onSave: (section: Section, name: string, value: unknown) => Promise<boolean>;
  onDelete: (section: Section, name: string) => Promise<boolean>;
}

export function SectionPanels({ section, config, onSave, onDelete }: SectionPanelsProps) {
  const { access, platform } = config;
  const groups = Object.keys(access.groups).sort();
  const handlers = { onSave: (n: string, v: unknown) => onSave(section, n, v), onDelete: (n: string) => onDelete(section, n) };

  switch (section) {
    case "groups":
      return (
        <SectionPanel title="Access groups" help="Entra security groups RES-AIPLAT-<ENV>-<KEY>. Members get what the group is granted below." items={access.groups} summarize={(g) => `${g.members.length} member(s) · ${g.description}`} renderForm={(p) => <GroupForm {...p} />} {...handlers} />
      );
    case "mcp_servers":
      return (
        <SectionPanel title="MCP servers" help="Each server gets an APIM route /ai/mcp/<name>, a policy and the app role MCP.Invoke.<name>." items={access.mcp_servers} summarize={(s) => `${s.backend} · groups: ${s.groups.join(", ") || "none"}`} renderForm={(p) => <ServerForm {...p} groups={groups} approvedBackends={platform.approved_mcp_backends} />} {...handlers} />
      );
    case "models":
      return (
        <SectionPanel title="Models" help="Each model gets the app role LLM.Invoke.<name>; the LLM policy lets the listed groups' members call it." items={access.models} summarize={(m) => `groups: ${m.groups.join(", ") || "none"}`} renderForm={(p) => <ModelForm {...p} groups={groups} />} {...handlers} />
      );
    case "apps":
      return (
        <SectionPanel title="Applications" help="Callers of the platform: background apps get app roles, SSO frontends get delegated scopes and sign-in groups." items={access.apps} summarize={(a) => `${a.name} · ${a.sso_redirect_uris.length ? "SSO" : "background"} · ${a.owner}`} renderForm={(p) => <AppForm {...p} groups={groups} models={Object.keys(access.models).sort()} servers={Object.keys(access.mcp_servers).sort()} />} {...handlers} />
      );
  }
}
