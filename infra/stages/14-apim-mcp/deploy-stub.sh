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

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
sed -e "s|__REGISTRY__|$REGISTRY|" "$HERE/k8s/echo-stub.yaml" > "$WORK/echo-stub.yaml"

if [[ "$ACTION" == "apply" ]]; then
  # Also removes the mcp-gateway service account an earlier version created
  # with the workload identity annotation; the real service creates its own.
  CMD="kubectl -n mcp-gateway delete serviceaccount mcp-gateway --ignore-not-found && kubectl apply -f echo-stub.yaml && kubectl -n mcp-gateway rollout status deploy/echo-stub --timeout=180s && kubectl -n mcp-gateway get svc echo-stub -o wide"
else
  CMD="kubectl delete -f echo-stub.yaml --ignore-not-found"
fi

az aks command invoke -g "$RG" --name "$AKS" --file "$WORK/echo-stub.yaml" --command "$CMD"
