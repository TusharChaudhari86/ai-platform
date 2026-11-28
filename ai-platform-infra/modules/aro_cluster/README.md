# aro_cluster

Private Azure Red Hat OpenShift cluster with managed identities and workload identity (plan D3, §9.3).

- Private API server and ingress; egress through the firewall (`UserDefinedRouting`).
- One cluster identity and eight operator identities (OpenShift 4.19 set), with role assignments at the narrowest scope from Microsoft's table ([Understand managed identities in Azure Red Hat OpenShift](https://learn.microsoft.com/azure/openshift/howto-understand-managed-identities)): subnets, VNet or route table per operator; the cluster identity holds *Federated Credential* on each operator identity. The resource provider gets Network Contributor on the VNet and route table.
- The OIDC issuer comes from ARM API `2025-07-25` (`properties.clusterProfile.oidcIssuer`) through azapi, because azurerm does not export it.
- Worker count is a starting value; after creation, machine sets in GitOps own scaling.

## Gate G2

azurerm 5.15 supports `platform_workload_identity_profile`, so the expected route needs no AzAPI resource. G2 still requires a throwaway cluster: role names and operator names change between OpenShift minor versions, and the apply-infra identity can assign these roles only after bootstrap adds them to its delegable list.

## Not handled here

- Image pulls from the platform registry. ARO has no kubelet identity integration; GitOps configures a pull secret (registry token) or the image registry operator. Decide before M3.
- Machine sets, namespaces, egress IP objects and operators are cluster manifests owned by GitOps.
