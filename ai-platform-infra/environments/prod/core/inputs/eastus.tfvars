# Values in <angle brackets> come from M0 inventory or the gate named beside them.
subscription_id   = "<prod-subscription-guid>"
tenant_id         = "<tenant-guid>"
environment       = "prod"
zone              = "prod"
location          = "eastus"
unique_suffix     = "<org-code>"
apim_principal_id = "<apim-managed-identity-object-id>"

audit = {
  processing_units        = 2
  evidence_retention_days = "<compliance-retention-days>"
  evidence_locked         = false # true only after G4 and Compliance sign-off
}

# Model names, versions and capacity from M0 inventory (*-models.json) and quota.
models = {
  deployments = {
    "chat" = { model_name = "<model-name>", model_version = "<model-version>", capacity = "<capacity>" }
  }
}

alert_emails = {
  platform = "<platform-alerts-mailbox>"
}

tags = {
  owner       = "ai-platform"
  env         = "prod"
  data-class  = "confidential"
  cost-centre = "<approved-code>"
}
