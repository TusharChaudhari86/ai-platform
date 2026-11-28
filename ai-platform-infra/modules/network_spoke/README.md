# network_spoke

Spoke VNet for one zone and region (plan §9.1): ARO control-plane and worker subnets, a private endpoint subnet, a route table that sends all cluster egress to the approved firewall, and the spoke side of the hub peering.

- ARO subnets have no NSG, a `Microsoft.ContainerRegistry` service endpoint and no default outbound access. The master subnet disables private link service network policies, as ARO requires.
- The private endpoint subnet accepts only TCP 443, 5671 and 5672 from `VirtualNetwork`.
- The hub side of the peering and the firewall allow-list are network-team changes.

Inputs: `names` (from `modules/naming`), `location`, `resource_group_name`, `network`, `tags`. Outputs: `vnet_id`, `subnet_ids`, `route_table_id`.
