#!/usr/bin/env bash
# Deploys (or removes) the mcp-gateway stand-in on an environment's private AKS
# cluster through `az aks command invoke`, since the API server is not
# reachable from a laptop. Names and addresses come from the gateway stack's
# `stub` output, so the same script serves every environment.
#
# Usage: ./deploy-stub.sh <env> [apply|delete]      (default apply)
set -euo pipefail

ENV_NAME="${1:?Usage: $0 <env> [apply|delete]}"
ACTION="${2:-apply}"
[[ "$ACTION" == "apply" || "$ACTION" == "delete" ]] || { echo "Usage: $0 <env> [apply|delete]" >&2; exit 1; }

HERE="$(cd "$(dirname "$0")" && pwd)"
TF="$HERE/../../../tf"
IMAGE="echo-server:0.9.2"

STUB="$("$TF" "$ENV_NAME" gateway output -json stub)"
RG="$(jq -r .resource_group <<<"$STUB")"
AKS="$(jq -r .aks_name <<<"$STUB")"
REGISTRY="$(jq -r .registry_name <<<"$STUB")"
APIM_CIDR="$(jq -r .apim_subnet_prefix <<<"$STUB")"
LB_IP="$(jq -r '.servers.echo // empty' <<<"$STUB" | sed -E 's#^https?://##')"
[[ -n "$LB_IP" ]] || { echo "mcp_servers has no 'echo' entry in environments/$ENV_NAME/gateway.tfvars" >&2; exit 1; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
sed -e "s|__REGISTRY__|$REGISTRY.azurecr.io|" -e "s|__LB_IP__|$LB_IP|" -e "s|__APIM_CIDR__|$APIM_CIDR|" \
  "$HERE/k8s/echo-stub.yaml" >"$WORK/echo-stub.yaml"

if [[ "$ACTION" == "apply" ]]; then
  # AKS pulls only from the zone's registry; copy the image there once.
  if ! az acr repository show --name "$REGISTRY" --image "$IMAGE" -o none 2>/dev/null; then
    echo "Importing $IMAGE into $REGISTRY..."
    az acr import --name "$REGISTRY" --source "docker.io/ealen/$IMAGE" --image "$IMAGE" -o none
  fi
  CMD="kubectl apply -f echo-stub.yaml && kubectl -n mcp-gateway rollout status deploy/echo-stub --timeout=180s && kubectl -n mcp-gateway get svc echo-stub -o wide"
else
  CMD="kubectl delete -f echo-stub.yaml --ignore-not-found"
fi

az aks command invoke -g "$RG" --name "$AKS" --file "$WORK/echo-stub.yaml" --command "$CMD"
