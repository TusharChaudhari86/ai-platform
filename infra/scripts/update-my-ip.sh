#!/usr/bin/env bash
# Your public IP changed and Terraform gets 403 from the state account.
# This script:
#   1. adds your current IP to the state account's firewall with az (Terraform
#      cannot do it, because it must read state first);
#   2. replaces the old IP in operator_ips in environments/<zone>/zone.tfvars,
#      the one place it is written;
#   3. lists the stacks to re-apply so Azure matches the file again.
#
# Usage: scripts/update-my-ip.sh [zone]      (zone defaults to nonprod)
set -euo pipefail

ZONE="${1:-nonprod}"
INFRA="$(cd "$(dirname "$0")/.." && pwd)"
ZONE_FILE="$INFRA/environments/$ZONE/zone.tfvars"
BACKEND="$INFRA/environments/$ZONE/backend.hcl"
[[ -f "$ZONE_FILE" && -f "$BACKEND" ]] || { echo "No $ZONE_FILE or $BACKEND" >&2; exit 1; }

hcl_value() { grep -E "^[[:space:]]*$1[[:space:]]*=" "$BACKEND" | head -1 | cut -d'"' -f2; }
STATE_RG="$(hcl_value resource_group_name)"
STATE_ACCOUNT="$(hcl_value storage_account_name)"

NEW_IP="$(curl -s -4 --max-time 10 https://ifconfig.me)"
[[ "$NEW_IP" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || { echo "Could not read your public IP (got '$NEW_IP')" >&2; exit 1; }

OLD_IP="$(grep -E '^[[:space:]]*operator_ips[[:space:]]*=' "$ZONE_FILE" | grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' | head -1)"
if [[ "$OLD_IP" == "$NEW_IP" ]]; then
  echo "IP unchanged ($NEW_IP); nothing to do."
  exit 0
fi
echo "IP changed: ${OLD_IP:-none} -> $NEW_IP"

echo "Adding $NEW_IP to $STATE_ACCOUNT firewall..."
az storage account network-rule add -g "$STATE_RG" --account-name "$STATE_ACCOUNT" --ip-address "$NEW_IP" -o none

if [[ -n "$OLD_IP" ]]; then
  sed -i.bak "/^[[:space:]]*operator_ips[[:space:]]*=/s/\"$OLD_IP\"/\"$NEW_IP\"/" "$ZONE_FILE" && rm -f "$ZONE_FILE.bak"
  echo "Updated operator_ips in environments/$ZONE/zone.tfvars"
fi

echo
echo "Wait about 30 seconds for the firewall rule, then plan and apply:"
echo "  ./tf $ZONE bootstrap plan && ./tf $ZONE bootstrap apply     # state account: drops the old IP"
ENVS_LINE="$(grep -E '^[[:space:]]*environments[[:space:]]*=' "$ZONE_FILE" || true)"
for env_dir in "$INFRA"/environments/*/; do
  env_name="$(basename "$env_dir")"
  [[ -f "$env_dir/data.tfvars" ]] || continue
  grep -q "\"$env_name\"" <<<"$ENVS_LINE" || continue
  if grep -Eq '^[[:space:]]*operator_access_enabled[[:space:]]*=[[:space:]]*true' "$env_dir/data.tfvars"; then
    echo "  ./tf $env_name data plan && ./tf $env_name data apply           # Key Vault and Azure OpenAI firewalls"
  fi
done
