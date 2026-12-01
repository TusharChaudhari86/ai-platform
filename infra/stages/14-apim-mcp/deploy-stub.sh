#!/usr/bin/env bash
# Deploys (or removes) the mcp-gateway stand-in on the private AKS cluster
# through `az aks command invoke`, since the API server is not reachable
# from the laptop.
#
# Usage: ./deploy-stub.sh [apply|delete]      (default apply)
set -euo pipefail

ACTION="${1:-apply}"
[[ "$ACTION" == "apply" || "$ACTION" == "delete" ]] || { echo "Usage: $0 [apply|delete]" >&2; exit 1; }

HERE="$(cd "$(dirname "$0")" && pwd)"
RG=rg-aiplat-dev-eus
AKS=aks-aiplat-dev-eus
REGISTRY=acraiplatnonprodtdc.azurecr.io

CLIENT_ID="$(az identity show -g "$RG" --name id-aiplat-dev-eus-mcp-gateway --query clientId -o tsv)"
[[ -n "$CLIENT_ID" ]] || { echo "mcp-gateway identity not found; apply stage 12 first" >&2; exit 1; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
sed -e "s|__CLIENT_ID__|$CLIENT_ID|" -e "s|__REGISTRY__|$REGISTRY|" "$HERE/k8s/echo-stub.yaml" > "$WORK/echo-stub.yaml"

if [[ "$ACTION" == "apply" ]]; then
  CMD="kubectl apply -f echo-stub.yaml && kubectl -n mcp-gateway rollout status deploy/echo-stub --timeout=180s && kubectl -n mcp-gateway get svc echo-stub -o wide"
else
  CMD="kubectl delete -f echo-stub.yaml --ignore-not-found"
fi

az aks command invoke -g "$RG" --name "$AKS" --file "$WORK/echo-stub.yaml" --command "$CMD"
