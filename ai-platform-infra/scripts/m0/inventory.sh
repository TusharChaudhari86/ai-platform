#!/usr/bin/env bash
# M0 read-only Azure inventory. Collects the facts gates G1, G2, G5 and G8 need.
#
# Every Azure call goes through `query`, which refuses any command that is not a
# read. Results land in .m0-inventory/<timestamp>/, which is git-ignored because
# it holds tenant details. Copy the answers into the gate tracker and tfvars.
#
# Required environment:
#   NONPROD_SUBSCRIPTION_ID, PROD_SUBSCRIPTION_ID
# Optional environment:
#   APIM_IDS          space-separated APIM resource IDs (nonprod and prod)
#   HUB_VNET_IDS      space-separated hub VNet resource IDs
#   DNS_SUBSCRIPTION_ID  subscription holding central private DNS zones
#   REGIONS           default "eastus westus westus3"
#   AGENT_SKU         default Standard_D2s_v5
set -euo pipefail

: "${NONPROD_SUBSCRIPTION_ID:?set NONPROD_SUBSCRIPTION_ID}"
: "${PROD_SUBSCRIPTION_ID:?set PROD_SUBSCRIPTION_ID}"
APIM_IDS="${APIM_IDS:-}"
HUB_VNET_IDS="${HUB_VNET_IDS:-}"
DNS_SUBSCRIPTION_ID="${DNS_SUBSCRIPTION_ID:-}"
REGIONS="${REGIONS:-eastus westus westus3}"
AGENT_SKU="${AGENT_SKU:-Standard_D2s_v5}"

PROVIDERS=(
  Microsoft.ApiManagement Microsoft.Authorization Microsoft.Cdn Microsoft.CognitiveServices
  Microsoft.Compute Microsoft.ContainerRegistry Microsoft.EventHub Microsoft.Insights
  Microsoft.KeyVault Microsoft.ManagedIdentity Microsoft.Network Microsoft.OperationalInsights
  Microsoft.ContainerService Microsoft.PolicyInsights Microsoft.Storage
)

OUT="${OUT_DIR:-.m0-inventory}/$(date -u +%Y%m%dT%H%M%SZ)"
mkdir -p "$OUT"
SUMMARY="$OUT/summary.tsv"
printf 'check\tstatus\tfile\n' > "$SUMMARY"

# Allow only read verbs. The verb is the last word before the first flag.
# Anything else is a bug in this script and stops it.
is_read_only() {
  local verb="" arg method=""
  local args=("$@")
  for arg in "${args[@]}"; do
    [[ "$arg" == --* ]] && break
    verb="$arg"
  done
  case "$verb" in
    show | list | get-versions | list-skus | list-usage) return 0 ;;
    rest)
      for ((i = 0; i < ${#args[@]} - 1; i++)); do
        [[ "${args[$i]}" == "--method" ]] && method="${args[$((i + 1))]}"
      done
      [[ "$method" == "get" ]]
      ;;
    *) return 1 ;;
  esac
}

query() {
  local name="$1"; shift
  if ! is_read_only "$@"; then
    echo "refusing non-read command for $name: az $*" >&2
    exit 2
  fi
  local file="$OUT/$name.json"
  if az "$@" --only-show-errors -o json > "$file" 2> "$file.err"; then
    rm -f "$file.err"
    printf '%s\tok\t%s\n' "$name" "$file" >> "$SUMMARY"
  else
    printf '%s\tfailed\t%s.err\n' "$name" "$file" >> "$SUMMARY"
  fi
}

safe_name() { basename "$1" | tr -c 'A-Za-z0-9._-' '_'; }

query account account show

for zone_sub in "nonprod:$NONPROD_SUBSCRIPTION_ID" "prod:$PROD_SUBSCRIPTION_ID"; do
  zone="${zone_sub%%:*}"; sub="${zone_sub#*:}"
  for provider in "${PROVIDERS[@]}"; do
    query "$zone-provider-$provider" provider show --namespace "$provider" --subscription "$sub" \
      --query '{namespace:namespace,state:registrationState}'
  done
  query "$zone-feature-encryption-at-host" feature show --namespace Microsoft.Compute \
    --name EncryptionAtHost --subscription "$sub" --query '{name:name,state:properties.state}'

  for region in $REGIONS; do
    query "$zone-$region-agent-sku" vm list-skus --location "$region" --size "$AGENT_SKU" --all \
      --subscription "$sub" --query '[].{name:name,zones:locationInfo[0].zones,restrictions:restrictions}'
    query "$zone-$region-compute-quota" vm list-usage --location "$region" --subscription "$sub" \
      --query "[?currentValue != limit].{name:name.value,used:currentValue,limit:limit}"
  done
done

for region in $REGIONS; do
  query "$region-aks-versions" aks get-versions --location "$region" --subscription "$PROD_SUBSCRIPTION_ID"
  query "$region-ubuntu-image" vm image list --location "$region" --publisher Canonical \
    --offer ubuntu-24_04-lts --sku server --all --subscription "$PROD_SUBSCRIPTION_ID" --query '[-1]'
  query "$region-models" cognitiveservices model list --location "$region" --subscription "$PROD_SUBSCRIPTION_ID" \
    --query '[].{name:model.name,version:model.version,format:model.format,skus:model.skus[].name}'
done

for apim_id in $APIM_IDS; do
  query "apim-$(safe_name "$apim_id")" resource show --ids "$apim_id" --query '{
    name:name, location:location, sku:sku, zones:zones,
    vnetType:properties.virtualNetworkType, platformVersion:properties.platformVersion,
    publicNetworkAccess:properties.publicNetworkAccess,
    privateEndpointConnections:properties.privateEndpointConnections,
    additionalLocations:properties.additionalLocations, identity:identity}'
done

for vnet_id in $HUB_VNET_IDS; do
  query "hub-$(safe_name "$vnet_id")" network vnet show --ids "$vnet_id" --query '{
    location:location, addressSpace:addressSpace.addressPrefixes, dnsServers:dhcpOptions.dnsServers,
    subnets:subnets[].{name:name,prefix:addressPrefix},
    peerings:virtualNetworkPeerings[].{remote:remoteVirtualNetwork.id,state:peeringState,gatewayTransit:allowGatewayTransit}}'
done

if [[ -n "$DNS_SUBSCRIPTION_ID" ]]; then
  query private-dns-zones network private-dns zone list --subscription "$DNS_SUBSCRIPTION_ID" \
    --query "[?starts_with(name, 'privatelink')].{name:name,id:id}"
fi

# Tenant consent settings: pre-authorisation only controls access if user consent is blocked.
query entra-authorization-policy rest --method get \
  --url https://graph.microsoft.com/v1.0/policies/authorizationPolicy

echo "Inventory written to $OUT"
column -t -s $'\t' "$SUMMARY"
