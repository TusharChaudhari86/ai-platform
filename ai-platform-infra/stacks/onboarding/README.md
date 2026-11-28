# onboarding stack

Applies one environment's onboarding manifests (plan §6, §9.6), run by `environments/<env>/onboarding` when a merge lands in the manifest repository.

The platform API is found by identifier URI; the gateway root owns it. Grants come from `modules/app_onboarding`. The pipeline runs `scripts/onboarding/validate_manifests.py --entra-check` first and passes its exclusion list as `excluded_app_keys`. When `scripts/ci/plan_checks.py --classify-onboarding` returns `auto`, the plan is applied without a second approval; anything else waits for review.
