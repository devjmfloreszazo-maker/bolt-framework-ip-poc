#!/usr/bin/env bash
# boltf-login.sh — Login interactivo del usuario contra Keycloak (Device Authorization Grant).
#
# Uso:  ./plugin/login/boltf-login.sh            # usuario test, IdP en la nube
#       source ./plugin/login/boltf-login.sh     # para exportar BOLTF_TOKEN en tu shell
#
# Requiere: curl, jq.
set -euo pipefail

IDP_BASE="${BOLTF_IDP_BASE:-https://boltf-idp.thankfulhill-4288b2be.northcentralus.azurecontainerapps.io}"
CLIENT_ID="${BOLTF_CLIENT_ID:-boltf-cli-device}"
REALM="$IDP_BASE/realms/boltf"
DEVICE_URL="$REALM/protocol/openid-connect/auth/device"
TOKEN_URL="$REALM/protocol/openid-connect/token"

echo "[boltf] Solicitando device code (cliente: $CLIENT_ID)..."
DEV=$(curl -s -X POST "$DEVICE_URL" -d "client_id=$CLIENT_ID" -d "scope=boltf:skills")
DEVICE_CODE=$(echo "$DEV" | jq -r .device_code)
USER_CODE=$(echo "$DEV"  | jq -r .user_code)
VERIFY=$(echo "$DEV"     | jq -r '.verification_uri_complete // .verification_uri')
INTERVAL=$(echo "$DEV"   | jq -r '.interval // 5')

echo ""
echo "  1) Abre:   $VERIFY"
echo "  2) Codigo: $USER_CODE"
echo "  3) Inicia sesion como 'test' y acepta."
echo ""
command -v xdg-open >/dev/null && xdg-open "$VERIFY" >/dev/null 2>&1 || true

while true; do
  sleep "$INTERVAL"
  RESP=$(curl -s -X POST "$TOKEN_URL" \
    -d "grant_type=urn:ietf:params:oauth:grant-type:device_code" \
    -d "device_code=$DEVICE_CODE" -d "client_id=$CLIENT_ID")
  TOKEN=$(echo "$RESP" | jq -r '.access_token // empty')
  if [ -n "$TOKEN" ]; then break; fi
  ERR=$(echo "$RESP" | jq -r '.error // empty')
  if [ "$ERR" = "authorization_pending" ] || [ "$ERR" = "slow_down" ]; then continue; fi
  echo "[boltf] Error: $ERR"; exit 1
done

export BOLTF_TOKEN="$TOKEN"
printf '%s' "$TOKEN" > .boltf-token.txt
echo "[boltf] OK. BOLTF_TOKEN exportado y guardado en .boltf-token.txt"
