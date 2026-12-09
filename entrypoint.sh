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
WARP_ENDPOINT="${WARP_ENDPOINT:-162.159.195.8:2408}"

API_BASE="https://api.cloudflareclient.com/v0a2158"
UA="okhttp/3.12.1"

calc_hash() {
    printf 'probe-v1|%s|%s|%s|%s|%s' "$WARP_LICENSE_KEY" "$SOCKS_PORT" "$SOCKS_USER" "$SOCKS_PASS" "$WARP_ENDPOINT" | sha256sum | awk '{print $1}'
}

write_conf() {
    local ep="$1"
    local priv="$2"
    local peer_pub="$3"
    local v4="$4"
    local v6="$5"
    {
        echo "[Interface]"
        echo "PrivateKey = $priv"
        echo "Address = $v4/32"
        if [ -n "$v6" ] && [ "$v6" != "null" ]; then
            echo "Address = $v6/128"
        fi
        echo "DNS = 1.1.1.1"
        echo "MTU = 1280"
        echo ""
        echo "[Peer]"
        echo "PublicKey = $peer_pub"
        echo "Endpoint = $ep"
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
}

test_endpoint() {
    local ep="$1"
    local priv="$2"
    local peer_pub="$3"
    local v4="$4"
    local v6="$5"

    write_conf "$ep" "$priv" "$peer_pub" "$v4" "$v6"

    /usr/local/bin/wireproxy -c "$CONF_FILE" >/dev/null 2>&1 &
    local wp_pid=$!
    sleep 3

    local ok=1
    local auth_arg=""
    if [ -n "$SOCKS_USER" ] && [ -n "$SOCKS_PASS" ]; then
        auth_arg="${SOCKS_USER}:${SOCKS_PASS}@"
    fi

    if curl -fsS --max-time 4 --socks5-hostname "${auth_arg}127.0.0.1:${SOCKS_PORT}" https://www.cloudflare.com/cdn-cgi/trace 2>/dev/null | grep -q "warp="; then
        ok=0
    fi

    kill "$wp_pid" 2>/dev/null || true
    wait "$wp_pid" 2>/dev/null || true
    return $ok
}

CURRENT_HASH="$(calc_hash)"
PREV_HASH=""
if [ -f "$LICENSE_HASH_FILE" ]; then
    PREV_HASH="$(cat "$LICENSE_HASH_FILE" 2>/dev/null || true)"
fi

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

if [ ! -f "$CONF_FILE" ] || [ "$CURRENT_HASH" != "$PREV_HASH" ]; then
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
    ADDR_V4="$(jq -r '.config.interface.addresses.v4' "$META_FILE")"
    ADDR_V6="$(jq -r '.config.interface.addresses.v6' "$META_FILE")"
    ACC_TYPE="$(jq -r '.account.account_type // "free"' "$META_FILE")"

    CANDIDATES="$WARP_ENDPOINT 162.159.195.8:2408 162.159.195.1:500 162.159.195.2:500 162.159.195.9:2408 162.159.195.10:500 162.159.195.4:500 162.159.195.1:2408 162.159.195.2:2408 162.159.195.10:2408"
    SELECTED_EP=""
    for ep in $CANDIDATES; do
        echo "[warp-wireproxy] Testando endpoint $ep (porta :$SOCKS_PORT)..."
        if test_endpoint "$ep" "$PRIV_KEY" "$PEER_PUB" "$ADDR_V4" "$ADDR_V6"; then
            SELECTED_EP="$ep"
            echo "[warp-wireproxy] Endpoint $ep validado com sucesso!"
            break
        fi
    done

    if [ -z "$SELECTED_EP" ]; then
        SELECTED_EP="$WARP_ENDPOINT"
        echo "[warp-wireproxy] Aviso: nenhum endpoint respondeu no probe inicial; usando $SELECTED_EP."
        write_conf "$SELECTED_EP" "$PRIV_KEY" "$PEER_PUB" "$ADDR_V4" "$ADDR_V6"
    fi

    printf '%s' "$CURRENT_HASH" > "$LICENSE_HASH_FILE"
    echo "[warp-wireproxy] Config gerado (conta: $ACC_TYPE, endpoint: $SELECTED_EP, SOCKS5 :$SOCKS_PORT)."
else
    echo "[warp-wireproxy] Reutilizando configuração existente em $CONF_FILE (porta :$SOCKS_PORT)."
fi

exec /usr/local/bin/wireproxy -c "$CONF_FILE"
