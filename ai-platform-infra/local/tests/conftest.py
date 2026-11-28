"""Fixtures: a fresh local stack per test, a controllable clock and request helpers."""

from __future__ import annotations

import itertools
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Callable

import pytest
from starlette.testclient import TestClient

from harness.apim_sim import ApimConfig
from harness.stack import LocalStack, build_stack

_ids = itertools.count(1)


@dataclass
class FakeClock:
    now: float = 1_000_000.0

    def __call__(self) -> float:
        return self.now

    def advance(self, seconds: float) -> None:
        self.now += seconds


@pytest.fixture
def clock() -> FakeClock:
    return FakeClock()


@pytest.fixture
def apim_config() -> ApimConfig:
    return ApimConfig()


@pytest.fixture
def stack(tmp_path: Path, apim_config: ApimConfig, clock: FakeClock) -> LocalStack:
    return build_stack(tmp_path, apim_config, clock=clock, varonis_timeout_seconds=0.2)


@pytest.fixture
def client(stack: LocalStack) -> TestClient:
    return TestClient(stack.app)


@pytest.fixture
def auth(stack: LocalStack) -> Callable[..., dict[str, str]]:
    def make(persona: str, **overrides: Any) -> dict[str, str]:
        return {"Authorization": f"Bearer {stack.entra.issue(persona, **overrides)}"}

    return make


def tool_call(tool: str, arguments: dict[str, Any] | None = None) -> dict[str, Any]:
    return {"jsonrpc": "2.0", "id": next(_ids), "method": "tools/call",
            "params": {"name": tool, "arguments": arguments or {}}}


def rpc(method: str) -> dict[str, Any]:
    return {"jsonrpc": "2.0", "id": next(_ids), "method": method, "params": {}}


def chat() -> dict[str, Any]:
    return {"messages": [{"role": "user", "content": "summarise the incident"}]}
