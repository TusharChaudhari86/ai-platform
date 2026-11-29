#!/usr/bin/env python3
"""Rule checks over `terraform show -json tfplan` output (plan section 8).

Rules:
  protected-delete  no delete or replace of clusters, vaults, Event Hubs namespaces,
                    storage accounts, registries or model accounts
  public-access     no public network access outside the edge roots
  required-tags     taggable resources being created or updated carry the required tags
  apim-prefix       every APIM object the platform manages is named aiplat-...

With --classify-onboarding the script runs no rules. It prints `auto` when the plan
only adds or removes app role assignments and pre-authorisations, else `review`.

Exit codes: 0 pass, 1 violations, 2 usage or input error.
"""
from __future__ import annotations

import argparse
import json
import sys
from collections.abc import Mapping, Sequence
from dataclasses import asdict, dataclass
from pathlib import Path
from typing import Any

EXIT_PASS = 0
EXIT_VIOLATIONS = 1
EXIT_USAGE = 2

ROOT_KINDS = ("bootstrap", "landing", "core", "cluster", "gateway", "edge", "onboarding")
PUBLIC_ROOT_KINDS = frozenset({"edge"})
# Reviewed exceptions. Each is bound to one root kind, resource type and address
# suffix, and the resource must also carry the matching public-access-exception
# tag. Adding an entry is a reviewed code change; a tag alone bypasses nothing.
APPROVED_PUBLIC_ACCESS_EXCEPTIONS: dict[str, tuple[str, str, str]] = {
    "G4-event-hubs-capture": (
        "core",
        "azurerm_storage_account",
        "module.audit.azurerm_storage_account.audit",
    ),
}

PROTECTED_TYPES = frozenset(
    {
        "azurerm_kubernetes_cluster",
        "azurerm_key_vault",
        "azurerm_eventhub_namespace",
        "azurerm_storage_account",
        "azurerm_container_registry",
        "azurerm_cognitive_account",
    }
)
# The same protection if a cluster is ever managed through AzAPI.
CLUSTER_AZAPI_TYPE_PREFIX = "Microsoft.ContainerService/managedClusters"

REQUIRED_TAGS = ("owner", "env", "data-class", "cost-centre")

APIM_TYPE_PREFIX = "azurerm_api_management_"
APIM_NAME_PREFIX = "aiplat-"

ONBOARDING_AUTO_TYPES = frozenset(
    {"azuread_app_role_assignment", "azuread_application_pre_authorized"}
)
CLASS_AUTO = "auto"
CLASS_REVIEW = "review"


class PlanInputError(Exception):
    """The plan file is missing, unreadable or not Terraform plan JSON."""


@dataclass(frozen=True)
class Violation:
    rule: str
    address: str
    message: str


# ---------------------------------------------------------------------------
# Plan access helpers
# ---------------------------------------------------------------------------


def load_plan(path: Path) -> dict[str, Any]:
    """Read and minimally validate plan JSON."""
    try:
        text = path.read_text(encoding="utf-8")
    except OSError as exc:
        raise PlanInputError(f"cannot read plan file {path}: {exc.strerror}") from exc
    try:
        plan = json.loads(text)
    except json.JSONDecodeError as exc:
        raise PlanInputError(
            f"{path} is not JSON (line {exc.lineno}): pass the output of "
            "`terraform show -json tfplan`, not the binary plan"
        ) from exc
    if not isinstance(plan, dict) or "format_version" not in plan:
        raise PlanInputError(f"{path} is not Terraform plan JSON: no format_version key")
    return plan


def managed_changes(plan: Mapping[str, Any]) -> list[dict[str, Any]]:
    """Return managed-resource changes. Data sources are reads, never changes."""
    changes = plan.get("resource_changes")
    if changes is None:
        return []
    if not isinstance(changes, list):
        raise PlanInputError("resource_changes is not a list")
    result = []
    for index, rc in enumerate(changes):
        if not isinstance(rc, dict) or not isinstance(rc.get("change"), dict):
            raise PlanInputError(f"resource_changes[{index}] has no change object")
        if not isinstance(rc["change"].get("actions"), list):
            raise PlanInputError(f"resource_changes[{index}] has no change.actions list")
        if rc.get("mode", "managed") == "managed":
            result.append(rc)
    return result


def actions(rc: Mapping[str, Any]) -> tuple[str, ...]:
    return tuple(rc["change"]["actions"])


def address(rc: Mapping[str, Any]) -> str:
    return str(rc.get("address", "<unknown address>"))


def after(rc: Mapping[str, Any]) -> dict[str, Any]:
    value = rc["change"].get("after")
    return value if isinstance(value, dict) else {}


def before(rc: Mapping[str, Any]) -> dict[str, Any]:
    value = rc["change"].get("before")
    return value if isinstance(value, dict) else {}


def after_unknown(rc: Mapping[str, Any]) -> dict[str, Any]:
    value = rc["change"].get("after_unknown")
    return value if isinstance(value, dict) else {}


def is_deleting(rc: Mapping[str, Any]) -> bool:
    """True for delete and for replace (delete then create, or create then delete)."""
    return any("delete" in action for action in actions(rc))


def is_pure_delete(rc: Mapping[str, Any]) -> bool:
    return actions(rc) == ("delete",)


# ---------------------------------------------------------------------------
# Rules
# ---------------------------------------------------------------------------


def is_protected(rc: Mapping[str, Any]) -> bool:
    rtype = rc.get("type", "")
    if rtype in PROTECTED_TYPES:
        return True
    if rtype != "azapi_resource":
        return False
    for state in (after(rc), before(rc)):
        if str(state.get("type", "")).startswith(CLUSTER_AZAPI_TYPE_PREFIX):
            return True
    return False


def check_protected_deletes(changes: Sequence[Mapping[str, Any]]) -> list[Violation]:
    return [
        Violation(
            "protected-delete",
            address(rc),
            f"plan would {'+'.join(actions(rc))} a protected resource ({rc.get('type')}); "
            "remove the change or delete it by a reviewed manual procedure",
        )
        for rc in changes
        if is_deleting(rc) and is_protected(rc)
    ]


def has_public_access(state: Mapping[str, Any]) -> bool:
    return (
        state.get("public_network_access_enabled") is True
        or state.get("public_network_access") == "Enabled"
    )


def check_public_access(
    changes: Sequence[Mapping[str, Any]], root_kind: str
) -> list[Violation]:
    if root_kind in PUBLIC_ROOT_KINDS:
        return []
    return [
        Violation(
            "public-access",
            address(rc),
            f"public network access is enabled; only {', '.join(sorted(PUBLIC_ROOT_KINDS))} "
            f"roots may expose public endpoints (this root is {root_kind})",
        )
        for rc in changes
        if not is_pure_delete(rc)
        and has_public_access(after(rc))
        and not has_approved_exception(rc, root_kind)
    ]


def has_approved_exception(rc: Mapping[str, Any], root_kind: str) -> bool:
    tags = after(rc).get("tags") or {}
    scope = APPROVED_PUBLIC_ACCESS_EXCEPTIONS.get(tags.get("public-access-exception", ""))
    if scope is None:
        return False
    kind, resource_type, address_suffix = scope
    return (
        root_kind == kind
        and rc.get("type") == resource_type
        and address(rc).endswith(address_suffix)
    )


def missing_tags(rc: Mapping[str, Any]) -> list[str]:
    """Required tags absent from the planned tags. Unknown values count as present."""
    unknown = after_unknown(rc).get("tags")
    if unknown is True:
        return []
    known = after(rc).get("tags") or {}
    unknown_keys = unknown if isinstance(unknown, dict) else {}
    return [
        tag
        for tag in REQUIRED_TAGS
        if not known.get(tag) and unknown_keys.get(tag) is not True
    ]


def check_required_tags(changes: Sequence[Mapping[str, Any]]) -> list[Violation]:
    violations = []
    for rc in changes:
        creating_or_updating = {"create", "update"} & set(actions(rc))
        if not creating_or_updating or "tags" not in after(rc):
            continue
        missing = missing_tags(rc)
        if missing:
            violations.append(
                Violation("required-tags", address(rc), f"missing tags: {', '.join(missing)}")
            )
    return violations


def apim_name_fields(rc: Mapping[str, Any]) -> tuple[dict[str, Any], dict[str, Any], list[str]]:
    """Return (state, unknown, fields) to check for one APIM resource."""
    has_after = rc["change"].get("after") is not None
    state = after(rc) if has_after else before(rc)
    unknown = after_unknown(rc) if has_after else {}
    present = set(state) | {k for k, v in unknown.items() if v is True}
    if "name" in present:
        fields = ["name"]
    elif "api_name" in present:
        fields = ["api_name"]
    else:
        fields = []
    if rc.get("type") == "azurerm_api_management_named_value" and "display_name" in present:
        fields.append("display_name")
    return state, unknown, fields


def check_apim_prefix(changes: Sequence[Mapping[str, Any]]) -> list[Violation]:
    violations = []
    for rc in changes:
        if not str(rc.get("type", "")).startswith(APIM_TYPE_PREFIX):
            continue
        state, unknown, fields = apim_name_fields(rc)
        if not fields:
            violations.append(
                Violation(
                    "apim-prefix",
                    address(rc),
                    "APIM object has no name or api_name; instance-wide objects "
                    "are not managed by the platform",
                )
            )
        for field in fields:
            message = apim_field_problem(field, state.get(field), unknown.get(field) is True)
            if message:
                violations.append(Violation("apim-prefix", address(rc), message))
    return violations


def apim_field_problem(field: str, value: Any, is_unknown: bool) -> str | None:
    if is_unknown:
        return f"{field} is unknown until apply, so the {APIM_NAME_PREFIX} prefix cannot be checked"
    if not isinstance(value, str) or not value.startswith(APIM_NAME_PREFIX):
        return f"{field} {value!r} does not start with {APIM_NAME_PREFIX}"
    return None


def run_checks(plan: Mapping[str, Any], root_kind: str) -> list[Violation]:
    changes = managed_changes(plan)
    return (
        check_protected_deletes(changes)
        + check_public_access(changes, root_kind)
        + check_required_tags(changes)
        + check_apim_prefix(changes)
    )


def classify_onboarding(plan: Mapping[str, Any]) -> str:
    """`auto` when every real change is a plain create or delete of an allowed type."""
    for rc in managed_changes(plan):
        acts = actions(rc)
        if acts in (("no-op",), ("read",)):
            continue
        if acts not in (("create",), ("delete",)) or rc.get("type") not in ONBOARDING_AUTO_TYPES:
            return CLASS_REVIEW
    return CLASS_AUTO


# ---------------------------------------------------------------------------
# Output
# ---------------------------------------------------------------------------


def format_report(violations: Sequence[Violation], root_kind: str, change_count: int) -> str:
    lines = [f"Plan checks for root kind '{root_kind}': {change_count} resource changes inspected."]
    if not violations:
        lines.append("PASS: no violations.")
        return "\n".join(lines)
    lines.append(f"FAIL: {len(violations)} violation(s).")
    for v in violations:
        lines.append(f"  [{v.rule}] {v.address}: {v.message}")
    return "\n".join(lines)


def write_json_report(path: Path, report: Mapping[str, Any]) -> None:
    try:
        path.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    except OSError as exc:
        raise PlanInputError(f"cannot write JSON report {path}: {exc.strerror}") from exc


def parse_args(argv: Sequence[str] | None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0])
    parser.add_argument("plan_json", type=Path, help="output of `terraform show -json tfplan`")
    parser.add_argument("--root-kind", required=True, choices=ROOT_KINDS)
    parser.add_argument("--json-report", type=Path, help="also write a JSON report here")
    parser.add_argument(
        "--classify-onboarding",
        action="store_true",
        help="print auto or review instead of running the rules (onboarding roots only)",
    )
    args = parser.parse_args(argv)
    if args.classify_onboarding and args.root_kind != "onboarding":
        parser.error("--classify-onboarding requires --root-kind onboarding")
    return args


def run(args: argparse.Namespace) -> int:
    plan = load_plan(args.plan_json)
    if args.classify_onboarding:
        classification = classify_onboarding(plan)
        print(classification)
        if args.json_report:
            write_json_report(args.json_report, {"classification": classification})
        return EXIT_PASS
    violations = run_checks(plan, args.root_kind)
    change_count = len(managed_changes(plan))
    print(format_report(violations, args.root_kind, change_count))
    if args.json_report:
        write_json_report(
            args.json_report,
            {
                "root_kind": args.root_kind,
                "resource_changes": change_count,
                "result": "fail" if violations else "pass",
                "violations": [asdict(v) for v in violations],
            },
        )
    return EXIT_VIOLATIONS if violations else EXIT_PASS


def main(argv: Sequence[str] | None = None) -> int:
    args = parse_args(argv)
    try:
        return run(args)
    except PlanInputError as exc:
        print(f"plan_checks: error: {exc}", file=sys.stderr)
        return EXIT_USAGE


if __name__ == "__main__":
    sys.exit(main())
