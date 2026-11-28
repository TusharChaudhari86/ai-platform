# key_vault

Key Vault for one environment and region (plan §9.2): RBAC authorisation, purge protection, no public access, private endpoint, audit logs to Log Analytics. Holds vendor tokens, API keys and the gateway session key. Secret values are seeded outside Terraform by their owners; this module never writes a secret.

`secret_readers` grants Key Vault Secrets User to service principals known at core time. Workload identities get their access from the cluster stack.
