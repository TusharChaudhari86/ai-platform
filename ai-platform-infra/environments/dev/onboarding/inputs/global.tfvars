# Values in <angle brackets> come from M0 inventory or the gate named beside them.
tenant_id      = "<tenant-guid>"
environment    = "dev"
identifier_uri = "api://<tenant-guid>/ai-platform-dev"

# The pipeline overrides both with -var: the manifest checkout and the validator's exclusion list.
manifests_root    = "../../../scripts/onboarding/examples"
excluded_app_keys = []
