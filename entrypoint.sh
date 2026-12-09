#!/bin/sh
set -eu

DATA_DIR="/data"
CONF_FILE="$DATA_DIR/wireproxy.conf"
META_FILE="$DATA_DIR/account.json"
LICENSE_HASH_FILE="$DATA_DIR/.license_hash"

SOCKS_PORT="${SOCKS_PORT:-1080}"
SOCKS_USER="${SOCKS_USER:-}"
SOCKS_PASS="${SOCKS_PASS:-}"
WARP_LICENSE_KEY="${WARP_LICENSE_KEY:-}"
WARP_ENDPOINT="${WARP_ENDPOINT:-162.159.192.10:2408}"

API_BASE="https://api.cloudflareclient.com/v0a2158"
UA="okhttp/3.12.1"

calc_hash() {
    printf '%s|%s|%s|%s' "$WARP_LICENSE_KEY" "$SOCKS_PORT" "$SOCKS_USER" "$SOCKS_PASS" | sha256sum | awk '{print $1}'
}

CURRENT_HASH="$(calc_hash)"
PREV_HASH=""
if [ -f "$LICENSE_HASH_FILE" ]; then
    PREV_HASH="$(cat "$LICENSE_HASH_FILE" 2>/dev/null || true)"
fi

if [ ! -f "$CONF_FILE" ] || [ "$CURRENT_HASH" != "$PREV_HASH" ]; then
    if [ ! -f "$META_FILE" ]; then
        echo "[warp-wireproxy] Registrando novo dispositivo na Cloudflare WARP..."
        PRIV_KEY="$(wg genkey)"
        PUB_KEY="$(printf '%s' "$PRIV_KEY" | wg pubkey)"
        TOS="$(date -u +%Y-%m-%dT%H:%M:%S.000Z)"

        REG_RESP="$(curl -fsSL -X POST "$API_BASE/reg" \
            -H "Content-Type: application/json" \
            -H "User-Agent: $UA" \
            -d "{\"key\":\"$PUB_KEY\",\"install_id\":\"\",\"fcm_token\":\"\",\"tos\":\"$TOS\",\"type\":\"Android\",\"locale\":\"en_US\"}")"

        printf '%s' "$REG_RESP" | jq --arg priv "$PRIV_KEY" '. + {private_key: $priv}' > "$META_FILE"
        chmod 600 "$META_FILE"
    fi

    DEVICE_ID="$(jq -r '.id' "$META_FILE")"
    TOKEN="$(jq -r '.token' "$META_FILE")"
    PRIV_KEY="$(jq -r '.private_key' "$META_FILE")"

    if [ -n "$WARP_LICENSE_KEY" ]; then
        echo "[warp-wireproxy] Vinculando WARP_LICENSE_KEY ao dispositivo $DEVICE_ID..."
        LIC_RESP="$(curl -sS -w "\n%{http_code}" -X PUT "$API_BASE/reg/$DEVICE_ID/account" \
            -H "Authorization: Bearer $TOKEN" \
            -H "Content-Type: application/json" \
            -H "User-Agent: $UA" \
            -d "{\"license\":\"$WARP_LICENSE_KEY\"}" || true)"
        LIC_CODE="$(printf '%s' "$LIC_RESP" | tail -n1)"
        LIC_BODY="$(printf '%s' "$LIC_RESP" | sed '$d')"
        if [ "$LIC_CODE" != "200" ]; then
            echo "[warp-wireproxy] Aviso: licença retornou HTTP $LIC_CODE ($LIC_BODY) - mantendo conta atual."
        else
            UPDATED="$(curl -fsSL -H "Authorization: Bearer $TOKEN" -H "User-Agent: $UA" "$API_BASE/reg/$DEVICE_ID" || true)"
            if [ -n "$UPDATED" ]; then
                printf '%s' "$UPDATED" | jq --arg priv "$PRIV_KEY" '. + {private_key: $priv}' > "$META_FILE"
            fi
        fi
    fi

    PEER_PUB="$(jq -r '.config.peers[0].public_key' "$META_FILE")"
    API_ENDPOINT_V4="$(jq -r '.config.peers[0].endpoint.v4 // empty' "$META_FILE" | sed 's/:0$/:2408/')"
    EFFECTIVE_ENDPOINT="${WARP_ENDPOINT_OVERRIDE:-${API_ENDPOINT_V4:-$WARP_ENDPOINT}}"
    ADDR_V4="$(jq -r '.config.interface.addresses.v4' "$META_FILE")"
    ADDR_V6="$(jq -r '.config.interface.addresses.v6' "$META_FILE")"
    ACC_TYPE="$(jq -r '.account.account_type // "free"' "$META_FILE")"

    {
        echo "[Interface]"
        echo "PrivateKey = $PRIV_KEY"
        echo "Address = $ADDR_V4/32"
        if [ -n "$ADDR_V6" ] && [ "$ADDR_V6" != "null" ]; then
            echo "Address = $ADDR_V6/128"
        fi
        echo "DNS = 1.1.1.1"
        echo "MTU = 1280"
        echo ""
        echo "[Peer]"
        echo "PublicKey = $PEER_PUB"
        echo "Endpoint = $EFFECTIVE_ENDPOINT"
        echo "AllowedIPs = 0.0.0.0/0, ::/0"
        echo "PersistentKeepalive = 25"
        echo ""
        echo "[Socks5]"
        echo "BindAddress = 0.0.0.0:$SOCKS_PORT"
        if [ -n "$SOCKS_USER" ] && [ -n "$SOCKS_PASS" ]; then
            echo "Username = $SOCKS_USER"
            echo "Password = $SOCKS_PASS"
        fi
    } > "$CONF_FILE"
    chmod 600 "$CONF_FILE"
    printf '%s' "$CURRENT_HASH" > "$LICENSE_HASH_FILE"
    echo "[warp-wireproxy] Config gerado (conta: $ACC_TYPE, SOCKS5 :$SOCKS_PORT)."
else
    echo "[warp-wireproxy] Reutilizando configuração existente em $CONF_FILE (porta :$SOCKS_PORT)."
fi

exec /usr/local/bin/wireproxy -c "$CONF_FILE"
