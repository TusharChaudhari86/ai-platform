# Module: network

A virtual network with subnets, one NSG per subnet, service endpoints and an optional route table to a firewall.

## What it guarantees

- No subnet has default outbound access.
- Each subnet gets its own NSG: Azure's default rules plus the `inbound_rules` listed for it.
- Service endpoints per subnet, so service firewalls can admit the subnet.
- Only private (RFC 1918) address space is accepted.

Used by: `env/foundation`.

## Inputs and outputs

See `variables.tf` and `outputs.tf`; every variable has a description and, where a wrong value is possible, a validation.

## Test

```bash
# from infra/
scripts/check.sh test modules/network
```

Tests use a mocked provider: no Azure sign-in, nothing is created.
