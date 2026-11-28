"""Token helper: output format, silent-first flow, and no token leakage."""

from __future__ import annotations

import json

import pytest

import token_helper
from token_helper import HelperError, acquire_token, parse_args, render_headers, run

TOKEN = "eyJ.fake.token-value"
ARGS = ["--client-id", "cid", "--tenant-id", "tid", "--scope", "api://tid/ai-platform-dev/mcp.invoke"]


class FakeApp:
    CONSOLE_WINDOW_HANDLE = object()

    def __init__(self, results, broker=True):
        self._results = list(results)
        self.calls: list[dict] = []
        self._enable_broker = broker

    def acquire_token_interactive(self, scopes, **kwargs):
        self.calls.append({"scopes": scopes, **kwargs})
        return self._results.pop(0)


OK = {"access_token": TOKEN, "token_type": "Bearer", "expires_in": 3600,
      "scope": "api://tid/ai-platform-dev/mcp.invoke", "token_source": "broker"}
NEEDS_UI = {"error": "interaction_required", "error_description": "AADSTS50076: MFA needed\nTrace ID: x"}


def test_render_headers_is_claude_code_format():
    assert json.loads(render_headers(TOKEN)) == {"Authorization": f"Bearer {TOKEN}"}


def test_silent_success_uses_prompt_none():
    app = FakeApp([OK])
    assert acquire_token(app, ["s"], allow_interactive=False)["access_token"] == TOKEN
    assert app.calls[0]["prompt"] == "none"
    assert app.calls[0]["parent_window_handle"] is FakeApp.CONSOLE_WINDOW_HANDLE


def test_silent_failure_without_interactive_raises():
    app = FakeApp([NEEDS_UI])
    with pytest.raises(HelperError, match="interaction_required: AADSTS50076: MFA needed"):
        acquire_token(app, ["s"], allow_interactive=False)
    assert len(app.calls) == 1


def test_interactive_fallback_when_allowed():
    app = FakeApp([NEEDS_UI, OK])
    assert acquire_token(app, ["s"], allow_interactive=True)["access_token"] == TOKEN
    assert "prompt" not in app.calls[1]


def test_interactive_failure_raises():
    with pytest.raises(HelperError, match="interactive sign-in failed"):
        acquire_token(FakeApp([NEEDS_UI, NEEDS_UI]), ["s"], allow_interactive=True)


def test_run_prints_headers_on_windows():
    out = run(parse_args(ARGS), app=FakeApp([OK]), platform="win32")
    assert json.loads(out)["Authorization"] == f"Bearer {TOKEN}"


def test_run_check_never_contains_token():
    out = run(parse_args([*ARGS, "--check"]), app=FakeApp([OK]), platform="win32")
    assert TOKEN not in out
    assert json.loads(out)["expires_in"] == 3600


def test_run_refuses_non_windows_without_interactive():
    with pytest.raises(HelperError, match="Windows-only"):
        run(parse_args(ARGS), app=FakeApp([OK]), platform="darwin")


def test_run_refuses_when_broker_inactive():
    with pytest.raises(HelperError, match="broker unavailable"):
        run(parse_args(ARGS), app=FakeApp([OK], broker=False), platform="win32")


def test_run_requires_settings(monkeypatch):
    for name in ("AIPLAT_CLIENT_ID", "AIPLAT_TENANT_ID", "AIPLAT_SCOPE"):
        monkeypatch.delenv(name, raising=False)
    with pytest.raises(HelperError, match="missing required"):
        run(parse_args([]), app=FakeApp([OK]), platform="win32")


def test_main_success_writes_only_json_to_stdout(monkeypatch, capsys):
    monkeypatch.setattr(token_helper, "run", lambda args: render_headers(TOKEN))
    assert token_helper.main(ARGS) == 0
    captured = capsys.readouterr()
    assert json.loads(captured.out) == {"Authorization": f"Bearer {TOKEN}"}
    assert captured.err == ""


def test_main_failure_keeps_stdout_empty(monkeypatch, capsys):
    def boom(args):
        raise HelperError("silent WAM sign-in failed (x)")

    monkeypatch.setattr(token_helper, "run", boom)
    assert token_helper.main(ARGS) == 1
    captured = capsys.readouterr()
    assert captured.out == ""
    assert "silent WAM sign-in failed" in captured.err


def test_main_unexpected_error_reports_type_only(monkeypatch, capsys):
    def boom(args):
        raise RuntimeError(f"something with {TOKEN}")

    monkeypatch.setattr(token_helper, "run", boom)
    assert token_helper.main(ARGS) == 1
    captured = capsys.readouterr()
    assert TOKEN not in captured.err
    assert "RuntimeError" in captured.err
