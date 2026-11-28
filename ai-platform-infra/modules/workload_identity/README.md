# workload_identity

User-assigned identity for one workload (plan §4), federated to exactly one Kubernetes service account through the cluster's OIDC issuer, with its role assignments. No secrets: the pod exchanges its service account token for an Entra token.

Used by the cluster stack for `mcp-gateway` and `first-party-ingest` in each hosted environment.
