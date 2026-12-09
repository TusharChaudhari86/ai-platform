"""The service: files, approvals, audit events and outputs.json, over the in-memory fakes."""

import json
from pathlib import Path
from typing import Any

import pytest
import yaml

from admin_ui.audit import event_hub_sender
from admin_ui.cli import run
from admin_ui.config import AccessConfig, ConfigError
from admin_ui.engine import ApplyError
from admin_ui.inputs import TfInputs, load_inputs
from admin_ui.service import ApprovalError, Service, Workspace
from tests.factories import OWNER, access_dict, platform_dict, reconciler_dict
from tests.fakes import FakeApim, FakeDirectory

TF = TfInputs.model_validate({**reconciler_dict(), "deployments": ["gpt-5-mini"]})
OTHER = "00000000-0000-0000-0000-0000000000a2"


class Env:
    def __init__(self, root: Path, platform: dict[str, Any] | None = None) -> None:
        config = root / "config" / "dev"
        config.mkdir(parents=True)
        (config / "platform.yaml").write_text(yaml.safe_dump(platform or platform_dict()))
        (config / "access.yaml").write_text(yaml.safe_dump(access_dict()))
        self.directory = FakeDirectory()
        self.directory.add_user("jdoe@contoso.example")
        self.apim = FakeApim()
        self.operator = OWNER
        self.sent: list[dict[str, Any]] = []
        self.fail_sending = False
        self.service = Service(
            workspace=Workspace(root, "dev"),
            inputs=lambda: TF,
            directory=lambda: self.directory,
            apim=lambda _tf: self.apim,
            operator_oid=lambda: self.operator,
            sender=lambda _tf: self.send,
        )

    def send(self, event: dict[str, Any]) -> None:
        if self.fail_sending:
            raise ConnectionError("hub unreachable")
        self.sent.append(event)


@pytest.fixture
def env(tmp_path: Path) -> Env:
    return Env(tmp_path)


def test_apply_writes_outputs_snapshot_and_one_event_per_change(env: Env) -> None:
    planned = env.service.plan()
    done = env.service.apply(planned.fingerprint, confirm_deletes=False)
    assert len(done) == len(planned.changes) == len(env.sent)
    event = env.sent[0]
    assert event["source"] == "/aiplat/dev/admin-ui" and event["type"] == "com.aiplat.access.change.v1"
    assert event["data"]["operator_oid"] == OWNER and event["data"]["request_id"] == planned.fingerprint
    outputs = json.loads(env.service.workspace.outputs.read_text())
    assert outputs["platform_api"]["identifier_uri"] == "api://aiplat-platform-api-dev"
    assert outputs["groups"]["MCP"]["mcp_servers"] == ["echo", "platform-tools"]
    assert outputs["mcp_servers"]["platform-tools"]["backend_url"] == "http://10.20.0.251/mcp/platform-tools"
    assert outputs["apps"]["sample-app"]["kind"] == "background" and outputs["apps"]["sample-app"]["client_id"]
    assert env.service.workspace.outputs.stat().st_mode & 0o077 == 0
    assert len(list((env.service.workspace.state / "applied").glob("*.json"))) == 1


def test_member_events_say_add_and_remove(env: Env) -> None:
    env.service.apply(env.service.plan().fingerprint, False)
    members = [e for e in env.sent if e["data"]["target_type"] == "group_member"]
    assert members and {e["data"]["action"] for e in members} == {"add"}


def test_events_that_cannot_be_sent_are_spooled_and_sent_next_time(env: Env) -> None:
    env.fail_sending = True
    env.service.apply(env.service.plan().fingerprint, False)
    spool = env.service.workspace.state / "access-events.spool"
    assert spool.stat().st_mode & 0o077 == 0 and env.sent == []
    queued = len(spool.read_text().splitlines())
    env.fail_sending = False
    data = access_dict()
    data["groups"]["MCP"]["description"] = "Changed."
    env.service.save_access(AccessConfig.model_validate(data))
    env.service.apply(env.service.plan().fingerprint, False)
    assert len(env.sent) == queued + 1 and not spool.exists()


def test_two_step_approval_needs_another_operator(tmp_path: Path) -> None:
    env = Env(tmp_path, {**platform_dict(), "approvals": {"require_distinct_approver": True}})
    fingerprint = env.service.plan().fingerprint
    with pytest.raises(ApprovalError, match="another operator"):
        env.service.apply(fingerprint, False)
    with pytest.raises(ApprovalError, match="ask for approval"):
        env.service.approve(fingerprint)
    env.service.request_approval(fingerprint)
    with pytest.raises(ApprovalError, match="You asked"):
        env.service.approve(fingerprint)
    env.operator = OTHER
    env.service.approve(fingerprint)
    env.operator = OWNER
    env.service.apply(fingerprint, False)
    assert env.sent[0]["data"]["approver_oid"] == OTHER


def test_saving_access_checks_references(env: Env) -> None:
    data = access_dict()
    data["models"]["gpt-5-mini"]["groups"] = ["GHOST"]
    with pytest.raises(ConfigError, match="GHOST"):
        env.service.save_access(AccessConfig.model_validate(data))


def test_outputs_need_an_applied_environment(env: Env) -> None:
    with pytest.raises(RuntimeError, match="apply first"):
        env.service.write_outputs()


def test_a_failed_apply_still_sends_its_events(env: Env) -> None:
    env.directory.fail_on = "create_group"  # Apply manages Entra only; APIM is edited live
    with pytest.raises(ApplyError):
        env.service.apply(env.service.plan().fingerprint, False)
    assert any(e["data"]["result"] == "failure" for e in env.sent)


# --- CLI ------------------------------------------------------------------------------


def test_cli_plan_then_apply(env: Env, capsys: pytest.CaptureFixture[str]) -> None:
    assert run(["dev", "plan"], lambda _e: env.service) == 0
    fingerprint = capsys.readouterr().out.strip().rsplit(" ", 1)[1]
    assert run(["dev", "apply", "--fingerprint", fingerprint], lambda _e: env.service) == 0
    assert "applied" in capsys.readouterr().out
    assert run(["dev", "outputs"], lambda _e: env.service) == 0


def test_cli_refuses_a_stale_fingerprint(env: Env, capsys: pytest.CaptureFixture[str]) -> None:
    assert run(["dev", "apply", "--fingerprint", "0000"], lambda _e: env.service) == 1
    assert "plan changed" in capsys.readouterr().err


def test_cli_request_and_approve(env: Env, capsys: pytest.CaptureFixture[str]) -> None:
    assert run(["dev", "request", "abc"], lambda _e: env.service) == 0
    assert run(["dev", "approve", "abc"], lambda _e: env.service) == 0
    assert json.loads(capsys.readouterr().out.splitlines()[-1])["approved_by"] == OWNER


# --- Terraform inputs ---------------------------------------------------------------------


def test_inputs_come_from_the_gateway_and_data_outputs(tmp_path: Path) -> None:
    calls: list[list[str]] = []

    def fake(args: list[str]) -> str:
        calls.append(args)
        return json.dumps(reconciler_dict() if args[2] == "gateway" else {"deployments": ["gpt-5-mini"]})

    tf = load_inputs(tmp_path, "dev", fake)
    assert tf.deployments == frozenset({"gpt-5-mini"}) and tf.group_name("LLM") == "RES-AIPLAT-DEV-LLM"
    assert [c[1:5] for c in calls] == [["dev", "gateway", "output", "-json"], ["dev", "data", "output", "-json"]]


def test_event_hub_sender_posts_and_raises_on_refusal() -> None:
    import httpx

    seen: list[httpx.Request] = []

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(request)
        return httpx.Response(201 if len(seen) == 1 else 401)

    send = event_hub_sender(
        "ns.servicebus.windows.net", "evh-llm", lambda: "tok", httpx.Client(transport=httpx.MockTransport(handler))
    )
    send({"id": "1"})
    assert str(seen[0].url) == "https://ns.servicebus.windows.net/evh-llm/messages"
    assert seen[0].headers["authorization"] == "Bearer tok"
    with pytest.raises(RuntimeError, match="401"):
        send({"id": "2"})


def test_the_approver_cannot_be_the_operator_who_applies(tmp_path: Path) -> None:
    env = Env(tmp_path, {**platform_dict(), "approvals": {"require_distinct_approver": True}})
    fingerprint = env.service.plan().fingerprint
    env.service.request_approval(fingerprint)
    env.operator = OTHER
    env.service.approve(fingerprint)
    with pytest.raises(ApprovalError, match="approved it"):
        env.service.apply(fingerprint, False)


def test_apply_never_touches_apim(env: Env) -> None:
    env.service.apply(env.service.plan().fingerprint, False)
    assert env.apim.calls == []


def test_live_apim_edits_are_audited(env: Env) -> None:
    from admin_ui.apim_live import ApiBody

    env.service.apply(env.service.plan().fingerprint, False)
    sent = len(env.sent)
    env.service.apim_live().put_api("orders", ApiBody(displayName="Orders", path="shop/orders"))
    kinds = [e["data"]["target_type"] for e in env.sent[sent:]]
    assert kinds == ["apim_route", "apim_policy"]
    assert env.sent[-1]["source"] == "/aiplat/dev/admin-ui" and env.sent[-1]["data"]["request_id"].startswith("live-")


def test_apim_overview_names_the_access_groups(env: Env) -> None:
    env.service.apply(env.service.plan().fingerprint, False)
    names = [g["name"] for g in env.service.apim_live().overview()["groups"]]
    assert names == ["LLM", "MCP", "SSO"]
