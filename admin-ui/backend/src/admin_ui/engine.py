"""Plan and apply: phases compare the config with live Entra and APIM, in dependency order.

Plan runs every phase without writing; objects that do not exist yet get
placeholder IDs ("new:<key>") so later phases can still show what they would do.
Apply first plans again and refuses if the plan changed since the operator saw
it (the fingerprint). Then it runs phase by phase, writing as it goes, so each
phase sees the IDs of the objects created before it. If a step fails, the
objects created in this run are removed again in reverse order (compensation);
updates are not reverted.
"""

import hashlib
import json
import logging
from collections.abc import Callable, Sequence
from dataclasses import dataclass, field
from typing import Any, Literal

from admin_ui.config import AccessConfig, PlatformConfig
from admin_ui.inputs import TfInputs
from admin_ui.ports import Apim, Directory, Obj

log = logging.getLogger(__name__)

Action = Literal["create", "update", "delete", "disable"]
NEW = "new:"


@dataclass(frozen=True)
class Change:
    kind: str  # app, service_principal, group, member, app_role_assignment, ... (the audit target type)
    target: str  # human-readable name of the object
    action: Action
    detail: str = ""
    run: Callable[[], Obj | None] = field(default=lambda: None, compare=False, repr=False)
    undo: Callable[[Obj | None], None] | None = field(default=None, compare=False, repr=False)
    record: str | None = None  # key under which the created object's IDs are kept for later phases
    digest: str = ""  # SHA-256 of what will be written, so the fingerprint binds content, not just targets

    def view(self) -> dict[str, str]:
        return {"kind": self.kind, "target": self.target, "action": self.action, "detail": self.detail}


@dataclass
class Ctx:
    tf: TfInputs
    platform: PlatformConfig
    access: AccessConfig
    directory: Directory
    apim: Apim
    dry_run: bool = True
    ids: dict[str, Obj] = field(default_factory=dict)

    def remember(self, key: str, obj: Obj | None) -> None:
        if obj is not None:
            self.ids[key] = obj

    def known(self, key: str) -> Obj:
        """IDs of an object a phase depends on; a placeholder when it is only planned."""
        return self.ids.get(key) or {"id": f"{NEW}{key}", "appId": f"{NEW}{key}"}


def is_new(object_id: str) -> bool:
    return object_id.startswith(NEW)


Phase = Callable[[Ctx], list[Change]]


@dataclass(frozen=True)
class Plan:
    changes: list[Change]
    fingerprint: str

    @property
    def deletes(self) -> list[Change]:
        return [c for c in self.changes if c.action == "delete"]

    def view(self) -> dict[str, Any]:
        return {"fingerprint": self.fingerprint, "changes": [c.view() for c in self.changes]}


class ApplyError(RuntimeError):
    def __init__(self, message: str, done: Sequence[Change], failed: Change | None) -> None:
        super().__init__(message)
        self.done = list(done)
        self.failed = failed


def payload_digest(payload: Any) -> str:
    return hashlib.sha256(json.dumps(payload, sort_keys=True, default=str).encode()).hexdigest()


def fingerprint(changes: list[Change]) -> str:
    """Full SHA-256 over every change and the digest of its content: an approval binds exactly this."""
    return payload_digest([{**c.view(), "digest": c.digest} for c in changes])


def plan(ctx: Ctx, phases: Sequence[Phase]) -> Plan:
    ctx.dry_run = True
    changes: list[Change] = []
    for phase in phases:
        found = phase(ctx)
        for change in found:
            if change.record and change.action == "create":
                ctx.remember(change.record, {"id": f"{NEW}{change.record}", "appId": f"{NEW}{change.record}"})
        changes += found
    return Plan(changes, fingerprint(changes))


Listener = Callable[[Change, str, str], None]  # change, result (success|failure), message


def apply(
    make_ctx: Callable[[], Ctx],
    phases: Sequence[Phase],
    expected: str,
    confirm_deletes: bool,
    listener: Listener,
) -> list[Change]:
    current = plan(make_ctx(), phases)
    if current.fingerprint != expected:
        raise ApplyError("The plan changed since you reviewed it; plan again.", [], None)
    if current.deletes and not confirm_deletes:
        raise ApplyError(f"The plan deletes {len(current.deletes)} object(s); confirm deletes to apply.", [], None)
    ctx = make_ctx()
    ctx.dry_run = False
    done: list[tuple[Change, Obj | None]] = []
    for phase in phases:
        for change in phase(ctx):
            try:
                result = change.run()
            except Exception as error:
                listener(change, "failure", str(error)[:500])
                _compensate(done, listener)
                message = f"{change.action} {change.kind} {change.target} failed: {error}"
                raise ApplyError(message, [c for c, _ in done], change) from error
            if change.record:
                ctx.remember(change.record, result)
            done.append((change, result))
            listener(change, "success", change.detail)
    return [c for c, _ in done]


def _compensate(done: list[tuple[Change, Obj | None]], listener: Listener) -> None:
    for change, result in reversed(done):
        if change.action != "create" or change.undo is None:
            continue
        try:
            change.undo(result)
            listener(Change(change.kind, change.target, "delete", "compensation"), "success", "rolled back")
        except Exception as error:  # keep undoing the rest; report each failure
            log.warning("compensation of %s %s failed: %s", change.kind, change.target, error)
            listener(Change(change.kind, change.target, "delete", "compensation"), "failure", str(error)[:500])


# --- comparing desired bodies with live objects ----------------------------------

IDENTITY_KEYS = ("id", "appId", "resourceAppId", "name")


def _empty_like(value: Any) -> Any:
    if isinstance(value, list):
        return []
    if isinstance(value, dict):
        return {}
    if isinstance(value, bool):
        return False
    if isinstance(value, str):
        return ""
    return None


def _by_identity(items: list[Any]) -> dict[str, Any] | None:
    if not items or not all(isinstance(i, dict) for i in items):
        return None
    key = next((k for k in IDENTITY_KEYS if all(k in i for i in items)), None)
    return {str(i[key]): i for i in items} if key else None


def differences(desired: Any, live: Any, path: str = "") -> list[str]:
    """Paths where live differs from desired; only what desired names is compared."""
    if live is None:
        live = _empty_like(desired)
    if isinstance(desired, dict):
        if not isinstance(live, dict):
            return [path or "."]
        return [d for k, v in desired.items() for d in differences(v, live.get(k), f"{path}.{k}" if path else k)]
    if isinstance(desired, list):
        if not isinstance(live, list):
            return [path]
        mine, theirs = _by_identity(desired), _by_identity(live)
        if mine is not None:
            if theirs is None or set(mine) != set(theirs):
                return [path]
            return [d for k, v in mine.items() for d in differences(v, theirs[k], f"{path}[{k}]")]
        if all(not isinstance(i, (dict, list)) for i in [*desired, *live]):
            return [] if sorted(map(str, desired)) == sorted(map(str, live)) else [path]
        return [] if desired == live else [path]
    return [] if desired == live else [path]
