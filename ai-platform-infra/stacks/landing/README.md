# landing stack

Zone foundation in one region (plan §9.1), applied by `environments/<zone>/landing` once per region.

- Spoke network (`modules/network_spoke`).
- Premium container registry: created in the zone's primary region with geo-replication to the others (`registry.mode = "create"`); other regions add a private endpoint to it (`"replica"`). Admin user, anonymous pull and export are off. Role assignment mode is set explicitly to `LegacyRegistryPermissions`, so the kubelet's AcrPull grant works.
- AKS control-plane identity `id-<prefix>-<zone>-aks-<region>` with Network Contributor on the spoke VNet (AKS links the central DNS zone to it) and the route table. It exists before the cluster so the network team can grant **Private DNS Zone Contributor on the central `privatelink.<region>.azmk8s.io` zone** to `aks_control_plane_identity.principal_id` between this apply and `cluster`.
- Log Analytics workspace (or the SOC's, `log_analytics.mode = "reference"`) and workspace-based Application Insights, both with shared-key ingestion off.

Resource group: `rg-<prefix>-<zone>-landing-<region>`, created by bootstrap.
