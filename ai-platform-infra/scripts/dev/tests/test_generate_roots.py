from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import generate_roots as gr  # noqa: E402


def test_variable_names_reads_only_top_level_variables() -> None:
    text = 'variable "zone" {\n  type = string\n}\n\nvariable "tags" {\n  type = map(string)\n}\n'
    assert gr.variable_names(text) == ["zone", "tags"]


def test_outputs_carry_sensitivity() -> None:
    text = 'output "a" {\n  value = 1\n}\n\noutput "b" {\n  value     = 2\n  sensitive = true\n}\n'
    assert gr.outputs(text) == [("a", False), ("b", True)]


def test_root_only_variables_skip_names_the_stack_declares() -> None:
    gateway = next(r for r in gr.ROOTS if r.path == "dev/gateway")
    assert gr.root_only_variables(gateway, ["tenant_id", "environment"]) == ["subscription_id", "apim_subscription_id"]


def test_onboarding_root_needs_no_subscription() -> None:
    onboarding = next(r for r in gr.ROOTS if r.path == "uat/onboarding")
    assert gr.root_only_variables(onboarding, []) == ["tenant_id"]


def test_every_root_maps_to_a_bootstrap_container() -> None:
    expected = {
        "nonprod": {"nonprod-landing", "nonprod-cluster", "nonprod-edge", "dev-core", "dev-gateway", "dev-onboarding", "uat-core", "uat-gateway", "uat-onboarding"},
        "prod": {"prod-landing", "prod-cluster", "prod-edge", "prod-core", "prod-gateway", "prod-onboarding"},
    }
    for zone, containers in expected.items():
        assert {r.container for r in gr.ROOTS if r.zone == zone} == containers


def test_production_regional_roots_cover_both_regions() -> None:
    for path in ("prod/landing", "prod/core", "prod/cluster"):
        root = next(r for r in gr.ROOTS if r.path == path)
        assert root.keys == ("eastus", "westus")


def test_main_passes_every_stack_variable_and_apim_alias() -> None:
    root = next(r for r in gr.ROOTS if r.path == "prod/edge")
    main = gr.render_main(root, ["zone", "apim"])
    assert 'source = "../../../stacks/edge"' in main
    assert "azurerm.apim = azurerm.apim" in main
    assert "zone = var.zone" in main and "apim = var.apim" in main


def test_backend_seed_names_state_key_and_container() -> None:
    root = next(r for r in gr.ROOTS if r.path == "prod/core")
    hcl = gr.render_backend_hcl(root, "westus")
    assert 'container_name       = "prod-core"' in hcl and 'key                  = "westus.tfstate"' in hcl


def test_repository_roots_are_in_sync() -> None:
    assert gr.run(check=True) == 0
