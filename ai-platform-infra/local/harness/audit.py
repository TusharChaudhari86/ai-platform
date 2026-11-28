"""Event Hubs and blob outbox stand-ins, written to local JSONL/JSON files.

`LocalEventHubs` appends one line per event to `<dir>/<hub>.jsonl`. Failures
can be injected to exercise the gateway's retry-then-outbox path (plan §4).
Capture into immutable storage (G4) is not simulated.
"""

from __future__ import annotations

import itertools
import json
import threading
import time
import uuid
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any


class SendFailed(Exception):
    pass


class CaptureUnavailable(Exception):
    """Neither the event stream nor the outbox accepted the event: the call must error."""


@dataclass
class LocalEventHubs:
    root: Path
    failures_left: int = 0
    down: bool = False
    _lock: threading.Lock = field(default_factory=threading.Lock, repr=False)

    def __post_init__(self) -> None:
        self.root.mkdir(parents=True, exist_ok=True)

    def fail_next(self, count: int) -> None:
        self.failures_left = count

    def send(self, hub: str, event: dict[str, Any]) -> None:
        with self._lock:
            if self.down:
                raise SendFailed("event hubs unavailable")
            if self.failures_left > 0:
                self.failures_left -= 1
                raise SendFailed("injected send failure")
            with (self.root / f"{hub}.jsonl").open("a", encoding="utf-8") as fh:
                fh.write(json.dumps(event, sort_keys=True) + "\n")

    def read(self, hub: str) -> list[dict[str, Any]]:
        path = self.root / f"{hub}.jsonl"
        if not path.exists():
            return []
        return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines()]


@dataclass
class LocalOutbox:
    """Blob outbox. Names sort by write time so replay keeps request before response."""

    root: Path
    down: bool = False
    _sequence: itertools.count = field(default_factory=itertools.count, repr=False)

    def __post_init__(self) -> None:
        self.root.mkdir(parents=True, exist_ok=True)

    def write(self, hub: str, event: dict[str, Any]) -> None:
        if self.down:
            raise SendFailed("outbox unavailable")
        name = f"{hub}--{time.time_ns():020d}-{next(self._sequence):08d}-{uuid.uuid4().hex}.json"
        (self.root / name).write_text(json.dumps(event, sort_keys=True), encoding="utf-8")

    def pending(self) -> list[Path]:
        return sorted(self.root.glob("*.json"), key=lambda p: p.name.split("--", 1)[1])

    def replay(self, hubs: LocalEventHubs) -> int:
        """Send every outbox event to its hub; delete each one that was sent."""
        sent = 0
        for path in self.pending():
            hub = path.name.split("--", 1)[0]
            hubs.send(hub, json.loads(path.read_text(encoding="utf-8")))
            path.unlink()
            sent += 1
        return sent


@dataclass
class CaptureWriter:
    """Retry the event stream, then fall back to the outbox, otherwise raise."""

    hubs: LocalEventHubs
    outbox: LocalOutbox
    attempts: int = 3

    def write(self, hub: str, event: dict[str, Any]) -> str:
        for _ in range(self.attempts):
            try:
                self.hubs.send(hub, event)
                return "event_hub"
            except SendFailed:
                continue
        try:
            self.outbox.write(hub, event)
            return "outbox"
        except SendFailed as exc:
            raise CaptureUnavailable(str(exc)) from exc
