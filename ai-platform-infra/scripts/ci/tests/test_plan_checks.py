"""Tests for plan_checks.py. Run: pytest scripts/ci/tests"""
from __future__ import annotations

import json
import sys
from pathlib import Path
from typing import Any

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import plan_checks as pc  # noqa: E402

FIXTURES = Path(__file__).parent / "fixtures"
GOOD_TAGS = {"owner": "o", "env": "dev", "data-class": "internal", "cost-centre": "cc"}


def rc(
    rtype: str,
    acts: list[str],
    after: dict[str, Any] | None = None,
    before: dict[str, Any] | None = None,
    after_unknown: dict[str, Any] | None = None,
    mode: str = "managed",
) -> dict[str, Any]:
    return {
        "address": f"{rtype}.x",
        "mode": mode,
        "type": rtype,
        "change": {
            "actions": acts,
            "before": before,
            "after": after,
            "after_unknown": after_unknown or {},
        },
    }


def plan(*changes: dict[str, Any]) -> dict[str, Any]:
    return {"format_version": "1.2", "resource_changes": list(changes)}


def rules(violations: list[pc.Violation]) -> list[str]:
    return [v.rule for v in violations]


# --- protected-delete -------------------------------------------------------


@pytest.mark.parametrize("rtype", sorted(pc.PROTECTED_TYPES))
@pytest.mark.parametrize("acts", [["delete"], ["delete", "create"], ["create", "delete"]])
def test_protected_types_cannot_be_deleted_or_replaced(rtype: str, acts: list[str]) -> None:
    result = pc.check_protected_deletes([rc(rtype, acts, before={"name": "n"})])
    assert rules(result) == ["protected-delete"]


def test_protected_update_and_create_are_allowed() -> None:
    changes = [
        rc("azurerm_key_vault", ["update"], after={}),
        rc("azurerm_key_vault", ["create"], after={}),
    ]
    assert pc.check_protected_deletes(changes) == []


def test_unprotected_delete_is_allowed() -> None:
    assert pc.check_protected_deletes([rc("azurerm_subnet", ["delete"])]) == []


@pytest.mark.parametrize("side", ["before", "after"])
def test_azapi_aro_cluster_is_protected(side: str) -> None:
    state = {"type": "Microsoft.RedHatOpenShift/openShiftClusters@2024-08-12-preview"}
    change = rc("azapi_resource", ["delete", "create"], **{side: state})
    assert rules(pc.check_protected_deletes([change])) == ["protected-delete"]


def test_other_azapi_resource_is_not_protected() -> None:
    change = rc("azapi_resource", ["delete"], before={"type": "Microsoft.Web/sites@2023-01-01"})
    assert pc.check_protected_deletes([change]) == []


# --- public-access ----------------------------------------------------------


@pytest.mark.parametrize(
    "after",
    [{"public_network_access_enabled": True}, {"public_network_access": "Enabled"}],
)
def test_public_access_fails_outside_edge(after: dict[str, Any]) -> None:
    result = pc.check_public_access([rc("azurerm_key_vault", ["create"], after=after)], "core")
    assert rules(result) == ["public-access"]
    assert "core" in result[0].message


EXCEPTION_TAGS = {"public-access-exception": "G4-event-hubs-capture"}


def tagged_public(rtype: str, address: str) -> dict[str, Any]:
    change = rc(rtype, ["create"], after={"public_network_access": "Enabled", "tags": EXCEPTION_TAGS})
    change["address"] = address
    return change


def test_public_access_allowed_for_the_approved_audit_account() -> None:
    change = tagged_public("azurerm_storage_account", "module.stack.module.audit.azurerm_storage_account.audit")
    assert pc.check_public_access([change], "core") == []


@pytest.mark.parametrize(
    ("rtype", "address", "root_kind"),
    [
        ("azurerm_storage_account", "module.stack.azurerm_storage_account.other", "core"),
        ("azurerm_key_vault", "module.stack.module.audit.azurerm_storage_account.audit", "core"),
        ("azurerm_storage_account", "module.stack.module.audit.azurerm_storage_account.audit", "landing"),
    ],
)
def test_approved_tag_on_any_other_resource_still_fails(rtype: str, address: str, root_kind: str) -> None:
    change = tagged_public(rtype, address)
    assert rules(pc.check_public_access([change], root_kind)) == ["public-access"]


def test_public_access_unapproved_exception_tag_still_fails() -> None:
    after = {"public_network_access": "Enabled", "tags": {"public-access-exception": "because-i-said-so"}}
    change = rc("azurerm_storage_account", ["create"], after=after)
    change["address"] = "module.stack.module.audit.azurerm_storage_account.audit"
    assert rules(pc.check_public_access([change], "core")) == ["public-access"]


def test_public_access_allowed_in_edge() -> None:
    change = rc("azurerm_cdn_frontdoor_profile", ["create"], after={"public_network_access": "Enabled"})
    assert pc.check_public_access([change], "edge") == []


@pytest.mark.parametrize(
    "after",
    [
        {"public_network_access_enabled": False},
        {"public_network_access": "Disabled"},
        {"public_network_access_enabled": None},
        {},
    ],
)
def test_private_or_unset_access_passes(after: dict[str, Any]) -> None:
    assert pc.check_public_access([rc("azurerm_key_vault", ["update"], after=after)], "core") == []


def test_public_access_ignored_for_deleted_resource() -> None:
    change = rc("azurerm_key_vault", ["delete"], before={"public_network_access_enabled": True})
    assert pc.check_public_access([change], "core") == []


# --- required-tags ----------------------------------------------------------


def test_tags_complete_passes() -> None:
    assert pc.check_required_tags([rc("azurerm_key_vault", ["create"], after={"tags": GOOD_TAGS})]) == []


def test_tags_missing_are_listed() -> None:
    change = rc("azurerm_key_vault", ["update"], after={"tags": {"owner": "o", "env": ""}})
    result = pc.check_required_tags([change])
    assert rules(result) == ["required-tags"]
    assert result[0].message == "missing tags: env, data-class, cost-centre"


def test_null_tags_on_taggable_resource_fail() -> None:
    result = pc.check_required_tags([rc("azurerm_key_vault", ["create"], after={"tags": None})])
    assert rules(result) == ["required-tags"]


def test_resource_without_tags_attribute_is_skipped() -> None:
    assert pc.check_required_tags([rc("azurerm_role_assignment", ["create"], after={"scope": "s"})]) == []


def test_wholly_unknown_tags_are_not_a_violation() -> None:
    change = rc("azurerm_key_vault", ["create"], after={}, after_unknown={"tags": True})
    assert pc.check_required_tags([change]) == []


def test_unknown_tag_values_count_as_present() -> None:
    change = rc(
        "azurerm_key_vault",
        ["create"],
        after={"tags": {"owner": "o", "env": "dev"}},
        after_unknown={"tags": {"data-class": True, "cost-centre": True}},
    )
    assert pc.check_required_tags([change]) == []


@pytest.mark.parametrize("acts", [["no-op"], ["delete"]])
def test_tags_not_checked_without_create_or_update(acts: list[str]) -> None:
    assert pc.check_required_tags([rc("azurerm_key_vault", acts, after={"tags": {}})]) == []


def test_replace_checks_tags() -> None:
    change = rc("azurerm_key_vault", ["delete", "create"], after={"tags": {}})
    assert rules(pc.check_required_tags([change])) == ["required-tags"]


# --- apim-prefix ------------------------------------------------------------


def test_apim_name_with_prefix_passes() -> None:
    change = rc("azurerm_api_management_api", ["create"], after={"name": "aiplat-dev-mcp"})
    assert pc.check_apim_prefix([change]) == []


def test_apim_name_without_prefix_fails() -> None:
    change = rc("azurerm_api_management_logger", ["create"], after={"name": "audit-logger"})
    result = pc.check_apim_prefix([change])
    assert rules(result) == ["apim-prefix"]
    assert "'audit-logger'" in result[0].message


def test_apim_api_name_checked_when_no_name() -> None:
    good = rc("azurerm_api_management_api_policy", ["update"], after={"api_name": "aiplat-dev-llm"})
    bad = rc("azurerm_api_management_api_operation", ["create"], after={"api_name": "orders"})
    result = pc.check_apim_prefix([good, bad])
    assert len(result) == 1 and "api_name" in result[0].message


def test_named_value_display_name_checked() -> None:
    change = rc(
        "azurerm_api_management_named_value",
        ["create"],
        after={"name": "aiplat-dev-kill-list", "display_name": "kill-list"},
    )
    result = pc.check_apim_prefix([change])
    assert len(result) == 1 and "display_name" in result[0].message


def test_apim_delete_uses_before_state() -> None:
    change = rc("azurerm_api_management_api", ["delete"], before={"name": "other-team-api"})
    assert rules(pc.check_apim_prefix([change])) == ["apim-prefix"]


def test_apim_unknown_name_fails_closed() -> None:
    change = rc("azurerm_api_management_backend", ["create"], after={}, after_unknown={"name": True})
    result = pc.check_apim_prefix([change])
    assert "unknown until apply" in result[0].message


def test_apim_object_without_name_fails() -> None:
    change = rc("azurerm_api_management_policy", ["create"], after={"xml_content": "<policies/>"})
    result = pc.check_apim_prefix([change])
    assert "no name or api_name" in result[0].message


def test_apim_instance_itself_not_checked() -> None:
    change = rc("azurerm_api_management", ["no-op"], after={"name": "shared-apim"})
    assert pc.check_apim_prefix([change]) == []


# --- run_checks and classification -----------------------------------------


def test_data_sources_are_ignored() -> None:
    data = rc("azurerm_key_vault", ["read"], after={"public_network_access_enabled": True}, mode="data")
    assert pc.run_checks(plan(data), "core") == []


def test_run_checks_on_violations_fixture() -> None:
    result = pc.run_checks(pc.load_plan(FIXTURES / "violations.json"), "core")
    assert sorted(rules(result)) == ["apim-prefix", "protected-delete", "public-access", "required-tags"]


def test_classify_auto_fixture() -> None:
    assert pc.classify_onboarding(pc.load_plan(FIXTURES / "onboarding_auto.json")) == "auto"


def test_classify_review_fixture() -> None:
    assert pc.classify_onboarding(pc.load_plan(FIXTURES / "onboarding_review.json")) == "review"


def test_classify_empty_plan_is_auto() -> None:
    assert pc.classify_onboarding(plan()) == "auto"


@pytest.mark.parametrize(
    "change",
    [
        rc("azuread_app_role_assignment", ["delete", "create"]),
        rc("azuread_application", ["create"]),
        rc("azuread_application_api_access", ["delete"]),
    ],
)
def test_classify_review_cases(change: dict[str, Any]) -> None:
    assert pc.classify_onboarding(plan(change)) == "review"


# --- input handling ---------------------------------------------------------


@pytest.mark.parametrize(
    ("name", "fragment"),
    [
        ("missing.json", "cannot read plan file"),
        ("not_json.json", "is not JSON"),
        ("no_format_version.json", "no format_version"),
    ],
)
def test_load_plan_errors(name: str, fragment: str) -> None:
    with pytest.raises(pc.PlanInputError, match=fragment):
        pc.load_plan(FIXTURES / name)


@pytest.mark.parametrize(
    ("bad", "fragment"),
    [
        ({"format_version": "1", "resource_changes": {}}, "not a list"),
        ({"format_version": "1", "resource_changes": [{"address": "a"}]}, "no change object"),
        ({"format_version": "1", "resource_changes": [{"change": {}}]}, "no change.actions"),
    ],
)
def test_malformed_resource_changes(bad: dict[str, Any], fragment: str) -> None:
    with pytest.raises(pc.PlanInputError, match=fragment):
        pc.managed_changes(bad)


# --- main -------------------------------------------------------------------


def test_main_pass(capsys: pytest.CaptureFixture[str], tmp_path: Path) -> None:
    report = tmp_path / "report.json"
    code = pc.main([str(FIXTURES / "clean.json"), "--root-kind", "core", "--json-report", str(report)])
    assert code == 0
    assert "PASS" in capsys.readouterr().out
    data = json.loads(report.read_text())
    assert data["result"] == "pass" and data["resource_changes"] == 3


def test_main_violations(capsys: pytest.CaptureFixture[str], tmp_path: Path) -> None:
    report = tmp_path / "report.json"
    code = pc.main([str(FIXTURES / "violations.json"), "--root-kind", "core", "--json-report", str(report)])
    assert code == 1
    out = capsys.readouterr().out
    assert "FAIL: 4 violation(s)" in out and "[protected-delete]" in out
    assert len(json.loads(report.read_text())["violations"]) == 4


def test_main_edge_allows_public_access(capsys: pytest.CaptureFixture[str]) -> None:
    code = pc.main([str(FIXTURES / "violations.json"), "--root-kind", "edge"])
    assert code == 1
    assert "[public-access]" not in capsys.readouterr().out


def test_main_empty_plan_passes() -> None:
    assert pc.main([str(FIXTURES / "empty.json"), "--root-kind", "bootstrap"]) == 0


def test_main_classify(capsys: pytest.CaptureFixture[str], tmp_path: Path) -> None:
    report = tmp_path / "c.json"
    args = [str(FIXTURES / "onboarding_auto.json"), "--root-kind", "onboarding", "--classify-onboarding"]
    assert pc.main([*args, "--json-report", str(report)]) == 0
    assert capsys.readouterr().out.strip() == "auto"
    assert json.loads(report.read_text()) == {"classification": "auto"}


def test_main_classify_requires_onboarding_root() -> None:
    with pytest.raises(SystemExit) as exc:
        pc.main([str(FIXTURES / "onboarding_auto.json"), "--root-kind", "core", "--classify-onboarding"])
    assert exc.value.code == 2


def test_main_bad_root_kind() -> None:
    with pytest.raises(SystemExit) as exc:
        pc.main([str(FIXTURES / "clean.json"), "--root-kind", "nope"])
    assert exc.value.code == 2


def test_main_input_error(capsys: pytest.CaptureFixture[str]) -> None:
    assert pc.main([str(FIXTURES / "not_json.json"), "--root-kind", "core"]) == 2
    assert "plan_checks: error" in capsys.readouterr().err


def test_main_report_write_error(tmp_path: Path) -> None:
    report = tmp_path / "missing-dir" / "r.json"
    assert pc.main([str(FIXTURES / "clean.json"), "--root-kind", "core", "--json-report", str(report)]) == 2
