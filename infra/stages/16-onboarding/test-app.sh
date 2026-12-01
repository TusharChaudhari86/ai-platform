#!/usr/bin/env bash
# Proves an onboarded application can use the platform with an app token:
#   1. creates a client secret that expires in 1 day and stores it only in
#      Key Vault (never printed, never in Terraform state);
#   2. signs in as the app (client credentials) for the platform API;
#   3. calls the LLM API (stage 13) and the MCP echo API (stage 14) through APIM.
#
# Usage: ./test-app.sh [manifest-name]          (default sample-app)
set -euo pipefail

APP="${1:-sample-app}"
HERE="$(cd "$(dirname "$0")" && pwd)"
KV=kv-aiplat-dev-eus-tdc
APIM=https://apim-aiplat-nonprod-eus-tdc.azure-api.net
SECRET_NAME="${APP}-client-secret"

export TENANT_ID CLIENT_ID
TENANT_ID="$(az account show --query tenantId -o tsv)"
CLIENT_ID="$(cd "$HERE" && terraform output -json apps | jq -r --arg a "$APP" '.[$a].client_id')"
[[ "$CLIENT_ID" =~ ^[0-9a-f-]{36}$ ]] || { echo "No onboarded app '$APP'; apply stage 16 first" >&2; exit 1; }

END="$(python3 -c 'import datetime as d; print((d.datetime.now(d.timezone.utc)+d.timedelta(days=1)).strftime("%Y-%m-%dT%H:%M:%SZ"))')"
echo "1. New client secret for $APP ($CLIENT_ID), expires $END, stored in $KV/$SECRET_NAME"
az ad app credential reset --id "$CLIENT_ID" --append --display-name "dev-test" --end-date "$END" \
    --query password -o tsv 2>/dev/null \
  | tr -d '\n' \
  | az keyvault secret set --vault-name "$KV" --name "$SECRET_NAME" --file /dev/stdin --expires "$END" -o none

echo "2. App token for the platform API (retries while Entra propagates the secret and roles)"
get_token() {
  az keyvault secret show --vault-name "$KV" --name "$SECRET_NAME" --query value -o tsv | python3 -c '
import json, os, sys, urllib.parse, urllib.request, base64
form = urllib.parse.urlencode({
    "client_id": os.environ["CLIENT_ID"],
    "client_secret": sys.stdin.read().strip(),
    "grant_type": "client_credentials",
    "scope": "api://aiplat-dev-platform-api/.default",
}).encode()
url = "https://login.microsoftonline.com/%s/oauth2/v2.0/token" % os.environ["TENANT_ID"]
try:
    token = json.load(urllib.request.urlopen(url, form))["access_token"]
except Exception:
    sys.exit(1)
payload = token.split(".")[1]; payload += "=" * (-len(payload) % 4)
if "roles" not in json.loads(base64.urlsafe_b64decode(payload)):
    sys.exit(1)
print(token)'
}
TOKEN=""
for _ in $(seq 1 12); do TOKEN="$(get_token || true)"; [[ -n "$TOKEN" ]] && break; sleep 10; done
[[ -n "$TOKEN" ]] || { echo "   no token with roles after 2 minutes" >&2; exit 1; }
echo "   roles: $(python3 -c 'import sys,json,base64; p=sys.argv[1].split(".")[1]; p+="="*(-len(p)%4); print(" ".join(json.loads(base64.urlsafe_b64decode(p))["roles"]))' "$TOKEN")"

echo "3. Calls through APIM"
LLM_STATUS="$(curl -s -o "$HERE/.llm.json" -w '%{http_code}' -X POST "$APIM/ai/llm/v1/chat/completions" \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"model":"gpt-5-mini","messages":[{"role":"user","content":"Reply with exactly: app ok"}],"max_completion_tokens":200}')"
echo "   LLM: HTTP $LLM_STATUS, answer: $(jq -r '.choices[0].message.content // .error // .' "$HERE/.llm.json" 2>/dev/null)"
rm -f "$HERE/.llm.json"

MCP_STATUS="$(curl -s -o "$HERE/.mcp.json" -w '%{http_code}' -X POST "$APIM/ai/mcp/echo/mcp" \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/list"}')"
echo "   MCP echo: HTTP $MCP_STATUS, caller seen by mcp-gateway: $(jq -r '.request.headers["x-aiplat-caller-id"] // .' "$HERE/.mcp.json" 2>/dev/null)"
rm -f "$HERE/.mcp.json"
