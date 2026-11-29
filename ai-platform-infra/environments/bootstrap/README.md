# bootstrap

Creates, once per trust zone, everything the pipeline needs before any other root can run (plan §8):

- operations VNet per region with plan and apply agent pools (`modules/ops_region`)
- geo-redundant, private, Entra-only state account with one container per root
- pipeline identities per role and region, with least-privilege access
- the resource groups the later roots deploy into

It is applied by a person in the bootstrap admin group, never by Jenkins.

## Access it grants

| Identity | Access |
|---|---|
| `plan` | Reader on the subscription; read on all state. Plans run with `-lock=false`. |
| `apply-infra` | Contributor on landing, cluster and core resource groups; may assign only the roles listed for each group's purpose in `delegable_roles`, only to service principals (the impersonation-capable *Managed Identity Operator* role only in the cluster group); writes landing, cluster and core state |
| `apply-gateway` | Reader on platform resource groups; writes gateway state. APIM rights come from the APIM owner. |
| `apply-edge` | Contributor on the edge resource group; writes edge state |
| `apply-onboarding` | Writes onboarding state. Entra rights per gate G3. |
| Bootstrap admin group | Writes bootstrap state only |
| Compliance group | Custom *AI Platform Evidence Legal Hold* role on each core resource group: set and clear legal holds, nothing else |

The plan pool holds only the `plan` identity, so merge request jobs never see apply credentials. The apply pool holds the four apply identities; Jenkins selects one per job by client ID.

## First run

Prerequisites are listed in [../../docs/m0-gates.md](../../docs/m0-gates.md). Run from a machine on the corporate network that resolves private DNS through the hub. Replace `nonprod` with `prod` for the production zone.

1. Fill `inputs/nonprod.tfvars` and `backends/nonprod.hcl`. Placeholders in angle brackets fail validation.
2. Start with local state, because the backend does not exist yet:

   ```bash
   cat > backend_override.tf <<'HCL'
   terraform {
     backend "local" {}
   }
   HCL
   terraform init
   terraform plan -var-file=inputs/nonprod.tfvars -out=tfplan
   terraform apply tfplan
   ```

3. Check that the state account name resolves to the private endpoint IP in the `agent_pools` region output, from this machine and from an agent.
4. Move state into the new backend and remove every local copy:

   ```bash
   rm backend_override.tf
   terraform init -migrate-state -backend-config=backends/nonprod.hcl
   rm -f terraform.tfstate terraform.tfstate.backup tfplan
   terraform plan -var-file=inputs/nonprod.tfvars   # expect no changes
   ```

5. Raise tickets from the `graph_grants_required` and `external_grants_required` outputs, and register each pool in Jenkins under its `jenkins_label`.

Later bootstrap changes use the same plan and apply commands with the remote backend.

## Known limits

- The role assignment condition and the agent cloud-init are tested only against mocked providers. The first real apply is their test.
- `delegable_roles` holds what AKS needs: Network Contributor and AcrPull on landing groups, Managed Identity Operator on cluster groups only. Private DNS Zone Contributor on the central AKS zone is granted by the network team, outside these groups.
- Agents install tools at boot from the internet through the firewall. A golden image (`agents.source_image_id`) removes that dependency.
- During an East US outage the state account must be failed over before Terraform can run in West US.
