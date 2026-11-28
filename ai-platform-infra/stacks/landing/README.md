# landing stack

Zone foundation in one region (plan §9.1), applied by `environments/<zone>/landing` once per region.

- Spoke network (`modules/network_spoke`).
- Premium container registry: created in the zone's primary region with geo-replication to the others (`registry.mode = "create"`); other regions add a private endpoint to it (`"replica"`). Admin user, anonymous pull and export are off.
- Log Analytics workspace (or the SOC's, `log_analytics.mode = "reference"`) and workspace-based Application Insights, both with shared-key ingestion off.

Resource group: `rg-<prefix>-<zone>-landing-<region>`, created by bootstrap.
