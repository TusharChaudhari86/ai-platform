"""Plan, approve and apply one environment: shared by the CLI and the web API."""

import hashlib
import json
import uuid
from collections.abc import Callable
from dataclasses import dataclass, field
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

from admin_ui import audit, engine
from admin_ui.apim_live import ApimLive
from admin_ui.config import (
    AccessConfig,
    ConfigError,
    PlatformConfig,
    check_references,
    load_access,
    load_platform,
    save_access,
)
from admin_ui.entra_live import EntraLive
from admin_ui.inputs import TfInputs
from admin_ui.live_outputs import build_live_outputs
from admin_ui.outputs import write_private_json
from admin_ui.policy_forms import FormContext
from admin_ui.ports import Apim, Directory
from admin_ui.reconcile import PHASES
from admin_ui.vault_client import KeyVaultSecrets, SecretStore


class ApprovalError(PermissionError):
    """Apply needs an approval it does not have."""


@dataclass(frozen=True)
class Workspace:
    root: Path  # the admin-ui folder
    env: str

    @property
    def config(self) -> Path:
        return self.root / "config" / self.env

    @property
    def state(self) -> Path:
        return self.root / "state" / self.env

    @property
    def outputs(self) -> Path:
        return self.state / "outputs.json"

    def request(self, fingerprint: str) -> Path:
        return self.state / "requests" / f"{fingerprint}.json"


@dataclass
class Service:
    workspace: Workspace
    inputs: Callable[[], TfInputs]
    directory: Callable[[], Directory]
    apim: Callable[[TfInputs], Apim]
    operator_oid: Callable[[], str]
    sender: Callable[[TfInputs], audit.Sender]
    # Where client secrets go; Key Vault from the Terraform outputs unless given.
    vault: Callable[[TfInputs], SecretStore] | None = None
    _tf: TfInputs | None = field(default=None, init=False)

    # --- config ---------------------------------------------------------------------

    def tf(self) -> TfInputs:
        if self._tf is None:
            self._tf = self.inputs()
        return self._tf

    def platform(self) -> PlatformConfig:
        return load_platform(self.workspace.config / "platform.yaml")

    def access(self) -> AccessConfig:
        return load_access(self.workspace.config / "access.yaml")

    def save_access(self, access: AccessConfig) -> None:
        check_references(access, self.platform(), self.tf().deployments)
        save_access(self.workspace.config / "access.yaml", access)

    def _ctx(self) -> engine.Ctx:
        tf, platform, access = self.tf(), self.platform(), self.access()
        check_references(access, platform, tf.deployments)
        return engine.Ctx(tf, platform, access, self.directory(), self.apim(tf))

    # --- plan, approve, apply -------------------------------------------------------------

    def _rebuild_only(self, rebuild: bool) -> None:
        if not rebuild:
            raise ValueError(
                "Entra and APIM are edited live in the portal; Plan/Apply from the config is only for rebuilding "
                "a new environment (pass rebuild=true), because it would overwrite live edits"
            )

    def plan(self, rebuild: bool = False) -> engine.Plan:
        """Rebuild only: the config files against live Entra and APIM."""
        self._rebuild_only(rebuild)
        return engine.plan(self._ctx(), PHASES)

    def request_approval(self, fingerprint: str) -> dict[str, Any]:
        record = {"fingerprint": fingerprint, "requested_by": self.operator_oid(), "approved_by": None}
        write_private_json(self.workspace.request(fingerprint), record)
        return record

    def approve(self, fingerprint: str) -> dict[str, Any]:
        path = self.workspace.request(fingerprint)
        if not path.is_file():
            raise ApprovalError("No request for this plan; ask for approval first.")
        record: dict[str, Any] = json.loads(path.read_text())
        approver = self.operator_oid()
        if self.platform().approvals.require_distinct_approver and approver == record["requested_by"]:
            raise ApprovalError("You asked for this change; another operator must approve it.")
        record = {**record, "approved_by": approver, "approved_at": _now()}
        write_private_json(path, record)
        return record

    def _approver(self, fingerprint: str) -> str | None:
        path = self.workspace.request(fingerprint)
        record = json.loads(path.read_text()) if path.is_file() else {}
        approver = record.get("approved_by")
        if self.platform().approvals.require_distinct_approver:
            if not approver:
                raise ApprovalError("This plan needs an approval by another operator before it can be applied.")
            if approver == self.operator_oid():
                raise ApprovalError("You approved it; another operator must apply it, or the one who asked.")
        return approver if isinstance(approver, str) else None

    def apply(self, fingerprint: str, confirm_deletes: bool, rebuild: bool = False) -> list[engine.Change]:
        self._rebuild_only(rebuild)
        approver = self._approver(fingerprint)
        tf = self.tf()
        context = audit.AuditContext(tf.environment, self.operator_oid(), fingerprint, approver)
        events: list[dict[str, Any]] = []

        def listen(change: engine.Change, result: str, message: str) -> None:
            events.append(audit.access_event(context, change, result, message))

        try:
            done = engine.apply(self._ctx, PHASES, fingerprint, confirm_deletes, listen)
        finally:
            if events:
                audit.send_or_spool(events, self.sender(tf), self.workspace.state / "access-events.spool")
        self.write_outputs()
        snapshot = {
            "time": _now(),
            "fingerprint": fingerprint,
            "config_digest": self.config_digest(),
            "operator": context.operator_oid,
            "changes": [c.view() for c in done],
        }
        write_private_json(self.workspace.state / "applied" / f"{_stamp()}.json", snapshot)
        return done

    # --- what has been applied --------------------------------------------------------

    def config_digest(self) -> str:
        """SHA-256 of both config files: changes whenever anything is edited."""
        digest = hashlib.sha256()
        for name in ("platform.yaml", "access.yaml"):
            digest.update((self.workspace.config / name).read_bytes())
        return digest.hexdigest()

    def history(self, limit: int = 20) -> list[dict[str, Any]]:
        """Recent applies, newest first: time, operator, fingerprint and the number of changes."""
        folder = self.workspace.state / "applied"
        files = sorted(folder.glob("*.json"), reverse=True)[:limit] if folder.is_dir() else []
        result = []
        for path in files:
            record = json.loads(path.read_text())
            result.append(
                {
                    "time": record.get("time"),
                    "operator": record.get("operator"),
                    "fingerprint": record.get("fingerprint"),
                    "changes": len(record.get("changes") or []),
                    "config_digest": record.get("config_digest"),
                }
            )
        return result

    def status(self) -> dict[str, Any]:
        """Whether the config holds edits that were not applied yet (compared with the last apply)."""
        recent = self.history(limit=1)
        last = recent[0] if recent else None
        return {
            "environment": self.workspace.env,
            "unapplied": last is None or last.get("config_digest") != self.config_digest(),
            "last_apply": last,
        }

    # --- live Entra -----------------------------------------------------------------------

    def _record(self, tf: TfInputs) -> Callable[[str, str, str, str, str], None]:
        def record(kind: str, target: str, action: str, detail: str, result: str) -> None:
            context_ = audit.AuditContext(tf.environment, self.operator_oid(), f"live-{uuid.uuid4().hex}")
            verb: engine.Action = "delete" if action == "delete" else "create" if action == "create" else "update"
            event = audit.access_event(context_, engine.Change(kind, target, verb, detail), result, detail)
            audit.send_or_spool([event], self.sender(tf), self.workspace.state / "access-events.spool")

        return record

    def _read_only(self) -> str:
        return (
            "This environment requires two-step approval" if self.platform().approvals.require_distinct_approver else ""
        )

    def entra_live(self) -> EntraLive:
        tf, platform = self.tf(), self.platform()
        graph: Any = self.directory()
        make = self.vault or (lambda t: KeyVaultSecrets(t.key_vault_uri))
        return EntraLive(graph, lambda: make(tf), tf, list(platform.owners), self._record(tf), self._read_only())

    # --- live APIM ------------------------------------------------------------------------

    def apim_live(self) -> ApimLive:
        tf, platform = self.tf(), self.platform()

        def context() -> FormContext:
            app = self.directory().find_app(tf.entra_names.platform_api)
            if app is None:
                raise RuntimeError("The platform API app does not exist yet; apply the Entra config first")
            return FormContext(tf, platform, str(app["appId"]))

        def approved() -> list[str]:
            gateway = [tf.mcp_gateway_url] if tf.mcp_gateway_url else []
            return [*platform.approved_mcp_backends, *gateway, tf.openai_endpoint]

        def record(kind: str, target: str, action: str, detail: str, result: str) -> None:
            context_ = audit.AuditContext(tf.environment, self.operator_oid(), f"live-{uuid.uuid4().hex}")
            verb: engine.Action = "delete" if action == "delete" else "create" if action == "create" else "update"
            change = engine.Change(kind, target, verb, detail)
            event = audit.access_event(context_, change, result, detail)
            audit.send_or_spool([event], self.sender(tf), self.workspace.state / "access-events.spool")

        read_only = (
            "This environment requires two-step approval" if platform.approvals.require_distinct_approver else ""
        )

        def groups() -> list[dict[str, str]]:
            prefix = f"{tf.entra_names.res_group_prefix}-"
            found = self.directory().groups_with_prefix(prefix)
            return sorted(
                ({"id": g["id"], "name": g["displayName"].removeprefix(prefix)} for g in found), key=lambda g: g["name"]
            )

        return ApimLive(self.apim(tf), context, approved, record, read_only, groups)

    def write_outputs(self) -> dict[str, Any]:
        """outputs.json from live Entra and APIM."""
        tf = self.tf()
        data = build_live_outputs(tf, self.platform(), self.directory(), self.apim(tf))
        write_private_json(self.workspace.outputs, data)
        return data


def _now() -> str:
    return datetime.now(UTC).isoformat(timespec="seconds")


def _stamp() -> str:
    return datetime.now(UTC).strftime("%Y%m%dT%H%M%SZ")


__all__ = ["ApprovalError", "ConfigError", "Service", "Workspace"]
