# Only the subnets DEV uses: AKS system nodes and APIM. No user node pool
# (aks.tfvars) and no private endpoints (service endpoints instead), so their
# subnets and NSGs are not created. Ranges stay fixed per subnet: aks_system
# 10.20.0.0/24, apim 10.20.3.0/24.
subnets = ["aks_system", "apim"]
