#!/usr/bin/env bash
# Your public IP changed and Terraform gets 403 from the state account.
# This script:
#   1. adds your current IP to the state account's firewall with az (Terraform
#      cannot do it, because it must read state first);
#   2. replaces the old IP with the new one in every env/<env>/*.tfvars;
#   3. lists the stages to re-apply so Azure matches the files again.
#
# Usage: infra/scripts/update-my-ip.sh [env]      (env defaults to dev)
set -euo pipefail

ENV_NAME="${1:-dev}"
INFRA_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ENV_DIR="$INFRA_DIR/env/$ENV_NAME"
BACKEND="$ENV_DIR/backend.hcl"
IP_FILE="$ENV_DIR/01-foundation.tfvars"

[[ -f "$BACKEND" && -f "$IP_FILE" ]] || { echo "No $BACKEND or $IP_FILE" >&2; exit 1; }

hcl_value() { grep -E "^\s*$1\s*=" "$BACKEND" | head -1 | cut -d'"' -f2; }
STATE_RG="$(hcl_value resource_group_name)"
STATE_ACCOUNT="$(hcl_value storage_account_name)"

NEW_IP="$(curl -s -4 --max-time 10 https://ifconfig.me)"
[[ "$NEW_IP" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || { echo "Could not read your public IP (got '$NEW_IP')" >&2; exit 1; }

OLD_IP="$(grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' "$IP_FILE" | head -1)"
if [[ "$OLD_IP" == "$NEW_IP" ]]; then
  echo "IP unchanged ($NEW_IP); nothing to do."
  exit 0
fi
echo "IP changed: $OLD_IP -> $NEW_IP"

echo "Adding $NEW_IP to $STATE_ACCOUNT firewall..."
az storage account network-rule add -g "$STATE_RG" --account-name "$STATE_ACCOUNT" --ip-address "$NEW_IP" -o none

FILES=$(grep -lF "\"$OLD_IP" "$ENV_DIR"/*.tfvars || true)
for f in $FILES; do
  sed -i.bak "s/\"$OLD_IP\([\"/]\)/\"$NEW_IP\1/g" "$f" && rm -f "$f.bak"
  echo "Updated $(basename "$f")"
done

echo
echo "Wait about 30 seconds for the firewall rule, then re-apply these stages (plan, check, apply):"
for f in $FILES; do
  echo "  stages/$(basename "$f" .tfvars)"
done
