# model_backend

Azure OpenAI (or Foundry, `kind = "AIServices"`) account for one environment and region (plan §9.2, D1): key authentication off, no public access, private endpoint, model deployments from an input map. Only the principals in `invokers` (the APIM managed identity) may call it, so applications cannot bypass the platform.

Deployment capacity is per-deployment quota; confirm regional quota in M0 inventory (`*-models.json`) before applying.
