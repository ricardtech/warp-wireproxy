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
WARP_ENDPOINTS="${WARP_ENDPOINTS:-}"

API_BASE="https://api.cloudflareclient.com/v0a2158"
UA="okhttp/3.12.1"

calc_hash() {
    printf 'probe-v3|%s|%s|%s|%s|%s|%s' "$WARP_LICENSE_KEY" "$SOCKS_PORT" "$SOCKS_USER" "$SOCKS_PASS" "$WARP_ENDPOINT" "$WARP_ENDPOINTS" | sha256sum | awk '{print $1}'
}

register_device() {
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
}

apply_license() {
    local dev_id="$1"
    local tok="$2"
    local priv="$3"
    if [ -n "$WARP_LICENSE_KEY" ]; then
        echo "[warp-wireproxy] Vinculando WARP_LICENSE_KEY ao dispositivo $dev_id..."
        LIC_RESP="$(curl -sS -w "\n%{http_code}" -X PUT "$API_BASE/reg/$dev_id/account" \
            -H "Authorization: Bearer $tok" \
            -H "Content-Type: application/json" \
            -H "User-Agent: $UA" \
            -d "{\"license\":\"$WARP_LICENSE_KEY\"}" || true)"
        LIC_CODE="$(printf '%s' "$LIC_RESP" | tail -n1)"
        LIC_BODY="$(printf '%s' "$LIC_RESP" | sed '$d')"
        if [ "$LIC_CODE" != "200" ]; then
            echo "[warp-wireproxy] Aviso: licença retornou HTTP $LIC_CODE ($LIC_BODY) - mantendo conta atual."
        else
            UPDATED="$(curl -fsSL -H "Authorization: Bearer $tok" -H "User-Agent: $UA" "$API_BASE/reg/$dev_id" || true)"
            if [ -n "$UPDATED" ]; then
                printf '%s' "$UPDATED" | jq --arg priv "$priv" '. + {private_key: $priv}' > "$META_FILE"
            fi
        fi
    fi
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
    sleep 4

    local ok=1
    local auth_arg=""
    if [ -n "$SOCKS_USER" ] && [ -n "$SOCKS_PASS" ]; then
        auth_arg="${SOCKS_USER}:${SOCKS_PASS}@"
    fi

    if curl -fsS --max-time 5 --socks5-hostname "${auth_arg}127.0.0.1:${SOCKS_PORT}" https://www.cloudflare.com/cdn-cgi/trace 2>/dev/null | grep -q "warp="; then
        ok=0
    fi

    kill "$wp_pid" 2>/dev/null || true
    wait "$wp_pid" 2>/dev/null || true
    return $ok
}

probe_all_endpoints() {
    local candidates="$1"
    local priv="$2"
    local peer_pub="$3"
    local v4="$4"
    local v6="$5"

    for ep in $candidates; do
        echo "[warp-wireproxy] Testando endpoint $ep (porta :$SOCKS_PORT)..."
        if test_endpoint "$ep" "$priv" "$peer_pub" "$v4" "$v6"; then
            echo "[warp-wireproxy] Endpoint $ep validado com sucesso!"
            SELECTED_EP="$ep"
            return 0
        fi
    done
    return 1
}

CURRENT_HASH="$(calc_hash)"
PREV_HASH=""
if [ -f "$LICENSE_HASH_FILE" ]; then
    PREV_HASH="$(cat "$LICENSE_HASH_FILE" 2>/dev/null || true)"
fi

if [ ! -f "$META_FILE" ]; then
    register_device
fi

if [ ! -f "$CONF_FILE" ] || [ "$CURRENT_HASH" != "$PREV_HASH" ]; then
    DEVICE_ID="$(jq -r '.id' "$META_FILE")"
    TOKEN="$(jq -r '.token' "$META_FILE")"
    PRIV_KEY="$(jq -r '.private_key' "$META_FILE")"

    apply_license "$DEVICE_ID" "$TOKEN" "$PRIV_KEY"

    PEER_PUB="$(jq -r '.config.peers[0].public_key' "$META_FILE")"
    ADDR_V4="$(jq -r '.config.interface.addresses.v4' "$META_FILE")"
    ADDR_V6="$(jq -r '.config.interface.addresses.v6' "$META_FILE")"
    ACC_TYPE="$(jq -r '.account.account_type // "free"' "$META_FILE")"

    CANDIDATES="${WARP_ENDPOINTS:-$WARP_ENDPOINT 162.159.195.8:2408 162.159.195.9:2408 162.159.192.8:2408 162.159.193.8:2408}"
    SELECTED_EP=""

    if ! probe_all_endpoints "$CANDIDATES" "$PRIV_KEY" "$PEER_PUB" "$ADDR_V4" "$ADDR_V6"; then
        echo "[warp-wireproxy] Nenhum endpoint respondeu com o dispositivo atual. Re-registrando dispositivo..."
        rm -f "$META_FILE"
        register_device
        DEVICE_ID="$(jq -r '.id' "$META_FILE")"
        TOKEN="$(jq -r '.token' "$META_FILE")"
        PRIV_KEY="$(jq -r '.private_key' "$META_FILE")"
        apply_license "$DEVICE_ID" "$TOKEN" "$PRIV_KEY"
        PEER_PUB="$(jq -r '.config.peers[0].public_key' "$META_FILE")"
        ADDR_V4="$(jq -r '.config.interface.addresses.v4' "$META_FILE")"
        ADDR_V6="$(jq -r '.config.interface.addresses.v6' "$META_FILE")"
        ACC_TYPE="$(jq -r '.account.account_type // "free"' "$META_FILE")"

        if ! probe_all_endpoints "$CANDIDATES" "$PRIV_KEY" "$PEER_PUB" "$ADDR_V4" "$ADDR_V6"; then
            SELECTED_EP="$WARP_ENDPOINT"
            echo "[warp-wireproxy] Aviso: fallback para $SELECTED_EP após re-registro."
            write_conf "$SELECTED_EP" "$PRIV_KEY" "$PEER_PUB" "$ADDR_V4" "$ADDR_V6"
        fi
    fi

    printf '%s' "$CURRENT_HASH" > "$LICENSE_HASH_FILE"
    echo "[warp-wireproxy] Config gerado (conta: $ACC_TYPE, endpoint: $SELECTED_EP, SOCKS5 :$SOCKS_PORT)."
else
    echo "[warp-wireproxy] Reutilizando configuração existente em $CONF_FILE (porta :$SOCKS_PORT)."
fi

/usr/local/bin/wireproxy -c "$CONF_FILE" &
WP_PID=$!

# Watchdog 24/7: valida conectividade real pelo túnel a cada 60s
(
    auth_arg=""
    if [ -n "$SOCKS_USER" ] && [ -n "$SOCKS_PASS" ]; then
        auth_arg="${SOCKS_USER}:${SOCKS_PASS}@"
    fi
    fails=0
    sleep 30
    while kill -0 "$WP_PID" 2>/dev/null; do
        if curl -fsS --max-time 6 --socks5-hostname "${auth_arg}127.0.0.1:${SOCKS_PORT}" https://www.cloudflare.com/cdn-cgi/trace 2>/dev/null | grep -q "warp="; then
            fails=0
        else
            fails=$((fails + 1))
            echo "[warp-wireproxy] Watchdog: falha $fails/2 no túnel :$SOCKS_PORT"
            if [ "$fails" -ge 2 ]; then
                echo "[warp-wireproxy] Watchdog: túnel degradado, forçando re-seleção de endpoint..."
                rm -f "$LICENSE_HASH_FILE"
                kill "$WP_PID" 2>/dev/null || true
                exit 1
            fi
        fi
        sleep 60
    done
) &

wait "$WP_PID"
