# network_spoke

Spoke VNet for one zone and region (plan §9.1): AKS system and user node subnets, a private endpoint subnet, a route table that sends all cluster egress to the approved firewall, and the spoke side of the hub peering.

- AKS uses Azure CNI Overlay, so node subnets hold node addresses only; pods use the overlay range set on the cluster. System subnet `/27` or larger; user subnet `/26` or larger, because it also holds surge nodes and the ingress controller's internal load balancer IP.
- Node subnets have no NSG (AKS manages the NSG on node NICs) and no default outbound access. The route table sends `0.0.0.0/0` to the firewall with route propagation off; the cluster uses outbound type `userDefinedRouting`.
- The private endpoint subnet accepts only TCP 443, 5671 and 5672 from `VirtualNetwork`.
- The hub side of the peering and the firewall allow-list (AKS required FQDNs) are network-team changes.

Inputs: `names` (from `modules/naming`), `location`, `resource_group_name`, `network`, `tags`. Outputs: `vnet_id`, `subnet_ids`, `route_table_id`.
