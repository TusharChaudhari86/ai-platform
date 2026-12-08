#!/usr/bin/env bash
# Checks the MCP path against the sequence diagram with your own user token:
#   1. no front token: APIM answers 401;
#   2. front token: APIM exchanges it on your behalf; the stand-in's Envoy
#      verified a server token for the mcp-gateway API, issued to the platform
#      API, for you, carrying an access group (RES) that grants the server;
#      your token and the server token never reach the echo server;
#   3. the correlation ID APIM sent the gateway comes back to you;
#   4. kill switch on: 503; off: 200 again;
#   5. the gateway checks tokens itself: inside the pod, past the network
#      policy, Envoy refuses no token and a forged token with 401;
#   6. more calls than the per-minute limit: 429.
# Tokens are decoded in memory and never printed.
#
# You must be in an access group that grants the server, for example:
#   ../identity/grant_access.py <env> <you> MCP
# (or add yourself to the group's members in the local admin UI and apply)
#
# Usage: ./test-mcp.sh <env> [server]          (default server: echo)
set -euo pipefail

ENV_NAME="${1:?Usage: $0 <env> [server]}"
SERVER="${2:-echo}"
HERE="$(cd "$(dirname "$0")" && pwd)"
TF="$HERE/../../../tf"
RECONCILED="${AIPLAT_RECONCILED:-$HERE/../../../../admin-ui/state/$ENV_NAME/outputs.json}"
[[ -f "$RECONCILED" ]] || { echo "No $RECONCILED; run Plan and Apply in the local admin UI for $ENV_NAME first" >&2; exit 1; }
AZURE_CLI_CLIENT_ID="04b07795-8ddb-461a-bbee-02f9e1bf7b46"

T="$("$TF" "$ENV_NAME" gateway output -json test)"
URL="$(jq -r .gateway_url <<<"$T")/ai/mcp/$SERVER/mcp"
APIM="$(jq -r .apim_name <<<"$T")"
RG="$(jq -r .resource_group <<<"$T")"
AKS="$(jq -r .aks_name <<<"$T")"
API_URI="$(jq -r .platform_api.identifier_uri "$RECONCILED")"
GATEWAY_ID="$(jq -r .gateway_api.client_id "$RECONCILED")"
FORWARDER_ID="$(jq -r .platform_api.client_id "$RECONCILED")"
KILL="$(jq -r .kill_switch.global "$RECONCILED")"
LIMIT="$(jq -r .rate_limits.mcp_calls_per_minute "$RECONCILED")"
SERVER_GROUPS="$(jq -c --arg s "$SERVER" '.mcp_servers[$s].group_ids // []' "$RECONCILED")"
ME="$(az ad signed-in-user show --query id -o tsv)"
TOKEN="$(az account get-access-token --scope "$API_URI/mcp.invoke" --query accessToken -o tsv)"
BODY='{"jsonrpc":"2.0","id":1,"method":"tools/list"}'

OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
FAILED=0
check() { if [[ "$2" == "$3" ]]; then echo "   ok    $1"; else echo "   FAIL  $1: expected '$3', got '$2'"; FAILED=1; fi; }
call() { curl -s -o "$OUT/body" -D "$OUT/headers" -w '%{http_code}' -X POST "$URL" -H "Content-Type: application/json" "$@" -d "$BODY"; }
call_as_me() { call -H "Authorization: Bearer $TOKEN"; }
seen() { jq -r --arg h "$1" '.request.headers[$h] // "absent"' "$OUT/body"; }

echo "1. No front token"
check "APIM answers 401" "$(call)" "401"

echo "2. Your front token (server token exchanged on your behalf)"
check "HTTP status" "$(call_as_me)" "200"
check "server token audience is the mcp-gateway API" "$(seen x-token-aud)" "$GATEWAY_ID"
check "server token was issued to the platform API" "$(seen x-token-azp)" "$FORWARDER_ID"
check "server token is for you" "$(seen x-token-oid)" "$ME"
check "server token scope" "$(seen x-token-scp)" "mcp.forward"
check "server token carries an access group that grants $SERVER" "$(jq -r --argjson want "$SERVER_GROUPS" '.request.headers["x-token-groups"] // "" | if . == "" then "none" else (@base64d | fromjson | map(select(. as $g | $want | index($g))) | if length > 0 then "yes" else "no" end) end' "$OUT/body")" "yes"
check "calling app (x-client-app) is the Azure CLI" "$(seen x-client-app)" "$AZURE_CLI_CLIENT_ID"
check "no token reaches the echo server" "$(seen authorization)" "absent"
check "spoofable x-aiplat-caller-id is gone" "$(seen x-aiplat-caller-id)" "absent"

echo "3. Correlation ID"
SENT="$(seen x-correlation-id)"
BACK="$(grep -i '^x-correlation-id:' "$OUT/headers" | tr -d '\r' | awk '{print $2}')"
check "gateway got one" "$([[ "$SENT" =~ ^[0-9a-f-]{36}$ ]] && echo yes || echo "$SENT")" "yes"
check "you got the same one back" "$BACK" "$SENT"

echo "4. Kill switch (takes up to a minute either way)"
az apim nv update -g "$RG" --service-name "$APIM" --named-value-id "$KILL" --value true -o none
STATUS=""
for _ in $(seq 1 12); do STATUS="$(call_as_me)"; [[ "$STATUS" == "503" ]] && break; sleep 5; done
check "on: 503" "$STATUS" "503"
az apim nv update -g "$RG" --service-name "$APIM" --named-value-id "$KILL" --value false -o none
for _ in $(seq 1 12); do STATUS="$(call_as_me)"; [[ "$STATUS" == "200" ]] && break; sleep 5; done
check "off: 200" "$STATUS" "200"

echo "5. The gateway checks tokens itself (inside the pod, about a minute)"
# A JWT-shaped token signed by nobody; never a real one.
FORGED="eyJhbGciOiJSUzI1NiIsInR5cCI6IkpXVCJ9.eyJhdWQiOiJ4In0.c2lnbmF0dXJl"
INSIDE="$(az aks command invoke -g "$RG" --name "$AKS" -o tsv --query logs --command "
  for auth in none forged; do
    if [ \$auth = none ]; then H=''; else H='Authorization: Bearer $FORGED'; fi
    kubectl -n mcp-gateway exec deploy/echo-stub -c echo -- \
      wget -S -q -O /dev/null --header \"\$H\" --post-data '{}' http://127.0.0.1:10000/mcp 2>&1 | grep -m1 'HTTP/' || true
  done")"
check "no token: 401" "$(sed -n 1p <<<"$INSIDE" | awk '{print $2}')" "401"
check "forged token: 401" "$(sed -n 2p <<<"$INSIDE" | awk '{print $2}')" "401"

echo "6. Rate limit ($LIMIT calls per minute)"
STATUS=""
for _ in $(seq 1 $((LIMIT + 5))); do STATUS="$(call_as_me)"; [[ "$STATUS" == "429" ]] && break; done
check "over the limit: 429" "$STATUS" "429"

[[ "$FAILED" == 0 ]] && echo "All checks passed." || { echo "Some checks failed." >&2; exit 1; }
