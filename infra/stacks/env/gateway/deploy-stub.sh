#!/usr/bin/env bash
# Deploys (or removes) the mcp-gateway stand-in (Envoy checking server tokens,
# in front of an echo server) on an environment's private AKS cluster through
# `az aks command invoke`, since the API server is not reachable from a laptop.
# Azure names come from the gateway stack's `stub` output; Entra IDs, the echo
# server's address and the groups that grant it come from the admin UI
# reconciler's outputs file (admin-ui/state/<env>/outputs.json). The same
# script serves every environment.
#
# Usage: ./deploy-stub.sh <env> [apply|delete]      (default apply)
set -euo pipefail

ENV_NAME="${1:?Usage: $0 <env> [apply|delete]}"
ACTION="${2:-apply}"
[[ "$ACTION" == "apply" || "$ACTION" == "delete" ]] || { echo "Usage: $0 <env> [apply|delete]" >&2; exit 1; }

HERE="$(cd "$(dirname "$0")" && pwd)"
TF="$HERE/../../../tf"
RECONCILED="${AIPLAT_RECONCILED:-$HERE/../../../../admin-ui/state/$ENV_NAME/outputs.json}"
[[ -f "$RECONCILED" ]] || { echo "No $RECONCILED; run Plan and Apply in the local admin UI for $ENV_NAME first" >&2; exit 1; }
# Public images. With a zone registry they are copied into it once and AKS
# pulls them from there; without one (DEV) AKS pulls them from Docker Hub.
IMAGES=("echo-server:0.9.2=docker.io/ealen/echo-server:0.9.2" "envoy:v1.39.6=docker.io/envoyproxy/envoy:v1.39.6")

STUB="$("$TF" "$ENV_NAME" gateway output -json stub)"
RG="$(jq -r .resource_group <<<"$STUB")"
AKS="$(jq -r .aks_name <<<"$STUB")"
REGISTRY="$(jq -r '.registry_name // empty' <<<"$STUB")"
image_ref() {
  local entry
  for entry in "${IMAGES[@]}"; do
    [[ "${entry%%=*}" == "$1" ]] || continue
    if [[ -n "$REGISTRY" ]]; then echo "$REGISTRY.azurecr.io/$1"; else echo "${entry#*=}"; fi
  done
}
ENVOY_IMAGE="$(image_ref envoy:v1.39.6)"
ECHO_IMAGE="$(image_ref echo-server:0.9.2)"
APIM_CIDR="$(jq -r .apim_subnet_prefix <<<"$STUB")"
LB_IP="$(jq -r '.mcp_servers.echo.backend_url // empty' "$RECONCILED" | sed -E 's#^https?://##')"
[[ -n "$LB_IP" ]] || { echo "No 'echo' MCP server in admin-ui/config/$ENV_NAME/access.yaml (or not applied yet)" >&2; exit 1; }
TENANT_ID="$(jq -r .tenant_id "$RECONCILED")"
GATEWAY_CLIENT_ID="$(jq -r .gateway_api.client_id "$RECONCILED")"
FORWARDER_CLIENT_ID="$(jq -r .platform_api.client_id "$RECONCILED")"
for id in "$TENANT_ID" "$GATEWAY_CLIENT_ID" "$FORWARDER_CLIENT_ID"; do
  [[ "$id" =~ ^[0-9a-f-]{36}$ ]] || { echo "$RECONCILED lacks tenant or client IDs; apply in the admin UI first" >&2; exit 1; }
done

# Access groups that grant the echo server, as one anchored regex for Envoy.
# None: no user gets through (fail closed); apps still do.
ECHO_GROUPS="$(jq -r '(.mcp_servers.echo.group_ids // []) | join(" ")' "$RECONCILED")"
for id in $ECHO_GROUPS; do
  [[ "$id" =~ ^[0-9a-f-]{36}$ ]] || { echo "mcp_servers.echo.group_ids holds a value that is not a group ID" >&2; exit 1; }
done
if [[ -n "$ECHO_GROUPS" ]]; then
  ECHO_GROUPS_REGEX="^($(tr ' ' '|' <<<"$ECHO_GROUPS"))\$"
else
  echo "No access group grants 'echo' (admin-ui/config/$ENV_NAME/access.yaml); users will get 403." >&2
  ECHO_GROUPS_REGEX='^$'
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
sed -e "s|__ENVOY_IMAGE__|$ENVOY_IMAGE|" -e "s|__ECHO_IMAGE__|$ECHO_IMAGE|" -e "s|__LB_IP__|$LB_IP|" -e "s|__APIM_CIDR__|$APIM_CIDR|" \
  -e "s|__TENANT_ID__|$TENANT_ID|g" -e "s|__GATEWAY_CLIENT_ID__|$GATEWAY_CLIENT_ID|g" -e "s|__FORWARDER_CLIENT_ID__|$FORWARDER_CLIENT_ID|g" \
  -e "s#__ECHO_GROUPS_REGEX__#$ECHO_GROUPS_REGEX#g" \
  "$HERE/k8s/echo-stub.yaml" >"$WORK/echo-stub.yaml"
CONFIG_HASH="$(shasum -a 256 "$WORK/echo-stub.yaml" | cut -c1-16)"
sed -i.bak "s|__ENVOY_CONFIG_HASH__|$CONFIG_HASH|" "$WORK/echo-stub.yaml" && rm "$WORK/echo-stub.yaml.bak"
if grep -q "__[A-Z_]*__" "$WORK/echo-stub.yaml"; then
  echo "Unfilled placeholder in echo-stub.yaml" >&2; exit 1
fi

if [[ "$ACTION" == "apply" ]]; then
  # Copy each image into the zone's registry once (only when there is one).
  for entry in ${REGISTRY:+"${IMAGES[@]}"}; do
    image="${entry%%=*}"
    source="${entry#*=}"
    if ! az acr repository show --name "$REGISTRY" --image "$image" -o none 2>/dev/null; then
      echo "Importing $image into $REGISTRY..."
      az acr import --name "$REGISTRY" --source "$source" --image "$image" -o none
    fi
  done
  CMD="kubectl apply -f echo-stub.yaml && kubectl -n mcp-gateway rollout status deploy/echo-stub --timeout=180s && kubectl -n mcp-gateway get svc echo-stub -o wide"
else
  CMD="kubectl delete -f echo-stub.yaml --ignore-not-found"
fi

az aks command invoke -g "$RG" --name "$AKS" --file "$WORK/echo-stub.yaml" --command "$CMD"
