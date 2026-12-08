"""One `com.aiplat.access.change.v1` CloudEvent per applied change (logging plan L7),
sent to the environment's LLM audit hub like grant_access.py does. Events that
cannot be sent are kept in a private spool file and sent first next time; the
change itself is never undone because of the audit trail.
"""

import json
import logging
import uuid
from collections.abc import Callable
from dataclasses import dataclass
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

import httpx

from admin_ui.engine import Change

log = logging.getLogger(__name__)
EVENT_TYPE = "com.aiplat.access.change.v1"
PRODUCER = "admin-ui"
Sender = Callable[[dict[str, Any]], None]


@dataclass(frozen=True)
class AuditContext:
    environment: str
    operator_oid: str
    request_id: str  # the plan's fingerprint: every change of one apply shares it
    approver_oid: str | None = None


def access_event(ctx: AuditContext, change: Change, result: str, message: str) -> dict[str, Any]:
    action = {"create": "add", "delete": "remove"}[change.action] if change.kind == "group_member" else change.action
    return {
        "specversion": "1.0",
        "id": str(uuid.uuid4()),
        "source": f"/aiplat/{ctx.environment}/{PRODUCER}",
        "type": EVENT_TYPE,
        "time": datetime.now(UTC).isoformat(timespec="milliseconds").replace("+00:00", "Z"),
        "correlationid": ctx.request_id,
        "environment": ctx.environment,
        "datacontenttype": "application/json",
        "data": {
            "action": action,
            "group_name": change.target,
            "group_id": None,
            "member_oid": "",
            "member_upn": None,
            "operator_oid": ctx.operator_oid,
            "reason": (message or change.detail or "admin UI apply")[:500],
            "result": result,
            "target_type": change.kind,
            "target_id": None,
            "request_id": ctx.request_id,
            "approver_oid": ctx.approver_oid,
        },
    }


def send_or_spool(events: list[dict[str, Any]], send: Sender, spool: Path) -> int:
    """Send spooled events first, then these; whatever fails stays in the spool. Returns how many were sent."""
    pending = [json.loads(line) for line in spool.read_text().splitlines() if line.strip()] if spool.exists() else []
    left: list[dict[str, Any]] = []
    sent = 0
    for event in [*pending, *events]:
        if left:
            left.append(event)
            continue
        try:
            send(event)
            sent += 1
        except Exception as error:  # any failure keeps the event for the next run
            log.warning("access-change event not sent (%s); kept in %s", type(error).__name__, spool.name)
            left.append(event)
    if left:
        spool.parent.mkdir(parents=True, exist_ok=True)
        spool.write_text("".join(json.dumps(e) + "\n" for e in left))
        spool.chmod(0o600)
    elif spool.exists():
        spool.unlink()
    return sent


def event_hub_sender(endpoint: str, hub: str, token: Callable[[], str], client: httpx.Client | None = None) -> Sender:
    """Event Hubs REST send with the operator's token (Azure Event Hubs Data Sender on the hub)."""
    http = client or httpx.Client(timeout=30)

    def send(event: dict[str, Any]) -> None:
        response = http.post(
            f"https://{endpoint}/{hub}/messages",
            content=json.dumps(event).encode(),
            headers={
                "Authorization": f"Bearer {token()}",
                "Content-Type": "application/atom+xml;type=entry;charset=utf-8",
            },
        )
        if response.status_code not in (200, 201):
            raise RuntimeError(f"Event Hubs answered HTTP {response.status_code}")

    return send
