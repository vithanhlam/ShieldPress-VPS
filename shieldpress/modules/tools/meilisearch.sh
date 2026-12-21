#!/bin/bash
# Meilisearch installer and per-domain search and CRM key manager.
set -euo pipefail

MEILI_VERSION="v1.12.0"
MEILI_BIN="/usr/local/bin/meilisearch"
MEILI_DATA="/var/lib/meilisearch"
MEILI_CONFIG="/etc/meilisearch.toml"
MEILI_SERVICE="/etc/systemd/system/meilisearch.service"
MEILI_URL="http://127.0.0.1:7700"
DOMAINS_ROOT="/home/domains"
UI_FILE="/opt/shieldpress/core/ui.sh"
[[ -f "$UI_FILE" ]] && source "$UI_FILE"

ok(){ printf '[OK] %s\n' "$*"; }
warn(){ printf '[WARN] %s\n' "$*"; }
fail(){ printf '[ERROR] %s\n' "$*" >&2; exit 1; }
[[ $EUID -eq 0 ]] || fail "Run with sudo/root."

read_master_key(){
    [[ -r "$MEILI_CONFIG" ]] || return 1
    sed -nE 's/^[[:space:]]*master_key[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' "$MEILI_CONFIG" | head -n1
}

install_meili(){
    local os glibc key current tmp curl_error
    os=$(sed -n 's/^PRETTY_NAME="\(.*\)"/\1/p' /etc/os-release | head -n1)
    glibc=$(ldd --version 2>/dev/null | head -n1 | grep -oE '[0-9]+\.[0-9]+$' || true)
    key=$(read_master_key 2>/dev/null || true)
    if [[ -z "$key" ]]; then key=$(openssl rand -hex 32); fi

    mkdir -p "$MEILI_DATA"
    chmod 755 "$MEILI_DATA"
    current=$("$MEILI_BIN" --version 2>/dev/null | grep -oE 'v[0-9.]+' || true)
    if [[ "$current" != "$MEILI_VERSION" ]]; then
        tmp=$(mktemp /tmp/meilisearch.XXXXXX)
        curl_error=$(mktemp /tmp/meilisearch-curl.XXXXXX)
        if ! curl -fL --progress-bar "https://github.com/meilisearch/meilisearch/releases/download/${MEILI_VERSION}/meilisearch-linux-amd64" -o "$tmp" 2>"$curl_error"; then
            warn "Could not download Meilisearch. Details:"
            sed -n '1,3p' "$curl_error"
            df -h /tmp /usr/local/bin 2>/dev/null || true
            rm -f "$tmp" "$curl_error"
            fail "Download failed. Check network access and free disk space, then retry."
        fi
        rm -f "$curl_error"
        if ! install -m 0755 "$tmp" "$MEILI_BIN"; then
            df -h /usr/local/bin /tmp 2>/dev/null || true
            ls -ld /usr/local/bin 2>/dev/null || true
            rm -f "$tmp"
            fail "Downloaded successfully, but could not install to $MEILI_BIN. Check disk space and directory permissions."
        fi
        rm -f "$tmp"
    fi
    "$MEILI_BIN" --version >/dev/null || fail "Meilisearch binary check failed."

    cat > "$MEILI_CONFIG" <<EOF
# Managed by ShieldPress
db_path = "$MEILI_DATA"
env = "production"
http_addr = "127.0.0.1:7700"
master_key = "$key"
no_analytics = true
log_level = "WARN"
EOF
    chmod 600 "$MEILI_CONFIG"
    cat > "$MEILI_SERVICE" <<EOF
[Unit]
Description=Meilisearch Search Engine
After=network.target

[Service]
ExecStart=$MEILI_BIN --config-file-path=$MEILI_CONFIG
Restart=on-failure
RestartSec=5
LimitNOFILE=65536

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
    systemctl enable --now meilisearch
    ok "Meilisearch $MEILI_VERSION is running ($os${glibc:+, glibc $glibc}). Existing data was preserved."
    printf 'Endpoint: %s (local server access)\n' "$MEILI_URL"
}

select_domain(){
    local -a dirs=() names=()
    local d name i choice
    echo "Configured domains:"
    for d in "$DOMAINS_ROOT"/*/; do
        [[ -f "$d/config/domain.env" ]] || continue
        name=$(sed -n 's/^DOMAIN=//p' "$d/config/domain.env" | head -n1)
        [[ -n "$name" ]] || continue
        dirs+=("${d%/}"); names+=("$name")
        printf ' %d) %s\n' "${#dirs[@]}" "$name"
    done
    ((${#dirs[@]})) || fail "No configured domains found."
    echo " 0) Back"
    read -r -p "Select domain: " choice || return 1
    case "${choice}" in 0|"") return 1 ;; esac
    [[ "$choice" =~ ^[1-9][0-9]*$ ]] && ((choice >= 1 && choice <= ${#dirs[@]})) || fail "Invalid selection."
    DOMAIN_PATH="${dirs[$((choice-1))]}"
    DOMAIN_NAME="${names[$((choice-1))]}"
    DOMAIN_ENV="$DOMAIN_PATH/config/domain.env"
    DOMAIN_INDEX="products_$(printf '%s' "$DOMAIN_NAME" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9_-]/_/g' | cut -c1-200)"
}

save_domain_key(){
    local uid="$1" value="$2" expires_at="$3" env_tmp
    env_tmp=$(mktemp "${DOMAIN_ENV}.XXXXXX")
    awk -v prefix="$KEY_PREFIX" '$0 !~ "^" prefix "(_UID|_EXPIRES_AT)?=" && $0 !~ /^MEILI_(HOST|INDEX)=/' "$DOMAIN_ENV" > "$env_tmp"
    {
        printf 'MEILI_HOST=%s\n' "$MEILI_URL"
        printf 'MEILI_INDEX=%s\n' "$DOMAIN_INDEX"
        printf '%s=%s\n' "$KEY_PREFIX" "$value"
        printf '%s_UID=%s\n' "$KEY_PREFIX" "$uid"
        printf '%s_EXPIRES_AT=%s\n' "$KEY_PREFIX" "$expires_at"
    } >> "$env_tmp"
    cat "$env_tmp" > "$DOMAIN_ENV"
    rm -f "$env_tmp"
    chmod 600 "$DOMAIN_ENV"
}

manage_key(){
    local action="$1" master response uid value expires_at old_uid="" confirm env_tmp
    local purpose="${2:-search}" KEY_PREFIX=MEILI_KEY label="Search-only" actions='"search"' suffix=""
    if [[ "$purpose" == crm ]]; then
        KEY_PREFIX=MEILI_CRM_KEY
        label="CRM sync"
        suffix="-crm"
        actions='"search","indexes.get","indexes.create","documents.add","documents.delete","settings.get","settings.update","tasks.get"'
    fi
    select_domain || return 0
    if [[ "$action" != show ]]; then
        master=$(read_master_key) || fail "Install Meilisearch first using option 1."
        [[ -n "$master" ]] || fail "No master key found in $MEILI_CONFIG."
        curl -fsS --max-time 10 "$MEILI_URL/health" >/dev/null || fail "Meilisearch is not responding at $MEILI_URL."
    fi
    case "$action" in
        create)
            if grep -q "^${KEY_PREFIX}_UID=" "$DOMAIN_ENV"; then
                read -r -p "A $label key is already saved. Create and replace it? [y/N]: " confirm
                [[ "$confirm" =~ ^[yY]$ ]] || return 0
                old_uid=$(sed -n "s/^${KEY_PREFIX}_UID=//p" "$DOMAIN_ENV" | head -n1)
            fi
            curl -fsS -X POST "$MEILI_URL/indexes" -H "Authorization: Bearer $master" -H 'Content-Type: application/json' \
                -d "{\"uid\":\"$DOMAIN_INDEX\",\"primaryKey\":\"post_id\"}" >/dev/null || true
            expires_at=$(date -u -d '+10 years' '+%Y-%m-%dT%H:%M:%SZ')
            response=$(curl -sS -X POST "$MEILI_URL/keys" -H "Authorization: Bearer $master" -H 'Content-Type: application/json' \
                -d "{\"name\":\"shieldpress-$DOMAIN_NAME$suffix\",\"description\":\"$label key for $DOMAIN_NAME\",\"actions\":[$actions],\"indexes\":[\"$DOMAIN_INDEX\"],\"expiresAt\":\"$expires_at\"}") || fail "Could not connect to the Meilisearch key API."
            uid=$(printf '%s' "$response" | sed -nE 's/.*"uid"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p')
            value=$(printf '%s' "$response" | sed -nE 's/.*"key"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p')
            [[ -n "$uid" && -n "$value" ]] || fail "Key creation failed: $response"
            save_domain_key "$uid" "$value" "$expires_at"
            if [[ -n "$old_uid" ]]; then
                curl -fsS -X DELETE "$MEILI_URL/keys/$old_uid" -H "Authorization: Bearer $master" >/dev/null \
                    && ok "Previous key revoked" || warn "Previous key could not be revoked; revoke it from the menu."
            fi
            ok "$label key created and saved to $DOMAIN_ENV (expires $expires_at)"
            show_connection "$label" "$value" "$expires_at"
            ;;
        show)
            value=$(sed -n "s/^${KEY_PREFIX}=//p" "$DOMAIN_ENV" | head -n1)
            [[ -n "$value" ]] || fail "No $label key saved for $DOMAIN_NAME."
            expires_at=$(sed -n "s/^${KEY_PREFIX}_EXPIRES_AT=//p" "$DOMAIN_ENV" | head -n1)
            show_connection "$label" "$value" "${expires_at:-unknown}"
            ;;
        revoke)
            uid=$(sed -n "s/^${KEY_PREFIX}_UID=//p" "$DOMAIN_ENV" | head -n1)
            [[ -n "$uid" ]] || fail "No managed key found for $DOMAIN_NAME."
            read -r -p "Revoke this domain's $label key? [y/N]: " confirm
            [[ "$confirm" =~ ^[yY]$ ]] || return 0
            curl -fsS -X DELETE "$MEILI_URL/keys/$uid" -H "Authorization: Bearer $master" >/dev/null || fail "Key revocation failed."
            env_tmp=$(mktemp "${DOMAIN_ENV}.XXXXXX")
            awk -v prefix="$KEY_PREFIX" '$0 !~ "^" prefix "(_UID|_EXPIRES_AT)?="' "$DOMAIN_ENV" > "$env_tmp"
            cat "$env_tmp" > "$DOMAIN_ENV"; rm -f "$env_tmp"; chmod 600 "$DOMAIN_ENV"
            ok "$label key revoked and removed from domain.env."
            ;;
    esac
}

show_connection(){
    printf '\nWebsite connection settings for %s\n' "$DOMAIN_NAME"
    printf '  Host / URL: %s\n  Index UID:  %s\n  API key (%s): %s\n  Expires: %s\n' "$MEILI_URL" "$DOMAIN_INDEX" "$1" "$2" "$3"
    printf '\nCopy these values into your website or CRM search settings.\n'
    printf '  MEILI_HOST=%s\n  MEILI_INDEX=%s\n  %s=%s\n' "$MEILI_URL" "$DOMAIN_INDEX" "$KEY_PREFIX" "$2"
    echo 'Save the settings, test the connection in your application, then run product sync with a CRM key.'
    echo 'The application backend must run on this server or use a private connection.'
    echo 'Browser and remote clients cannot reach this localhost URL. Use your website backend for searches.'
    echo 'Keep CRM sync keys on the backend only.'
}

connection_help(){
    select_domain || return 0
    printf '\nWebsite: %s\nHost: %s\nIndex: %s\n' "$DOMAIN_NAME" "$MEILI_URL" "$DOMAIN_INDEX"
    if curl -fsS --max-time 5 "$MEILI_URL/health" >/dev/null 2>&1; then
        ok 'Meilisearch is responding locally.'
    else
        warn 'Meilisearch is unavailable. Use option 1 to install or check the service.'
    fi
    echo '1. Create a CRM Sync Key (option 5) for importing and updating products.'
    echo '2. Create a Search Key (option 2) for read-only searches.'
    echo '3. Show the corresponding key (option 3 or 6) and copy the connection settings.'
    echo '4. Configure your application backend, test its connection, and synchronize products.'
    echo 'Your application needs a Meilisearch integration. Keys alone do not install one.'
    echo 'For remote websites, arrange a private connection to this server first.'
    echo 'For browser searches, use an endpoint on your website backend.'
    for prefix in MEILI_KEY MEILI_CRM_KEY; do
        if grep -q "^${prefix}=." "$DOMAIN_ENV"; then
            printf '  %s: Saved\n' "$prefix"
        else
            printf '  %s: Not created\n' "$prefix"
        fi
    done
}

while true; do
    if [[ -t 1 ]]; then clear || true; fi
    if declare -F sp_header >/dev/null; then
        sp_header "Meilisearch" "Website integration"
        sp_menu_grid \
            "1|Install / Update|blue" \
            "2|Create Search Key|green" \
            "3|Show Search Key|yellow" \
            "4|Revoke Search Key|red" \
            "5|Create CRM Sync Key|green" \
            "6|Show CRM Sync Key|yellow" \
            "7|Revoke CRM Sync Key|red" \
            "8|Website Connection Guide|cyan" \
            "0|Back|white"
        sp_prompt choice || break
    else
        printf '\nMeilisearch — Website integration\n'
        printf '  [1] Install / Update\n  [2] Create Search Key\n  [3] Show Search Key\n  [4] Revoke Search Key\n  [5] Create CRM Sync Key\n  [6] Show CRM Sync Key\n  [7] Revoke CRM Sync Key\n  [8] Website Connection Guide\n  [0] Back\n'
        read -r -p "Select option: " choice || break
    fi
    # Isolate each operation so a failure returns to this menu.
    set +e
    (
        set -e
        case "$choice" in
            1) install_meili ;;
            2) manage_key create ;;
            3) manage_key show ;;
            4) manage_key revoke ;;
            5) manage_key create crm ;;
            6) manage_key show crm ;;
            7) manage_key revoke crm ;;
            8) connection_help ;;
            0) exit 0 ;;
            *) fail "Invalid selection." ;;
        esac
    )
    set -e
    [[ "$choice" == 0 ]] && break
    read -r -p "Press Enter to return to Meilisearch..." _ || break
done
