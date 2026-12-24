#!/bin/bash
declare -F sp_header >/dev/null || source "${BASE_DIR:-/opt/shieldpress}/core/ui.sh"

DOMAINS_ROOT="${DOMAINS_ROOT:-/home/domains}"
GREEN="\e[32m"
RED="\e[31m"
YELLOW="\e[33m"
RESET="\e[0m"

clear
sp_header 'Domain List'
sp_table_header 0:Domain 10:Created 5:PHP 4:SSL 8:Status 3:WP 7:Size

TOTAL=0
declare -A sizes=()
while IFS=$'\t' read -r size path; do
    sizes["$path"]=$size
done < <(du -h --max-depth=1 "$DOMAINS_ROOT" 2>/dev/null)
for d in "$DOMAINS_ROOT"/*/; do
    [ -d "$d" ] || continue
    [ -f "$d/config/domain.env" ] || continue

    DOMAIN= CREATED= PHP_VER= SSL=
    while IFS='=' read -r key value; do
        case "$key" in
            DOMAIN) DOMAIN=${value//[[:space:]]/} ;;
            CREATED) CREATED=${value//[[:space:]]/} ;;
            PHP_VERSION) PHP_VER=${value//[[:space:]]/} ;;
            SSL) SSL=${value//[[:space:]]/} ;;
        esac
    done < "$d/config/domain.env"

    [ -z "$DOMAIN" ] && continue

    CLEAN=${DOMAIN//[^a-zA-Z0-9]/_}
    NGINX_CONF="/etc/nginx/conf.d/${CLEAN}.conf"

    # ===== STATUS =====
    LOCK_FILE="${NGINX_CONF}.lock"
    if [ -f "$LOCK_FILE" ] && [ -f "${NGINX_CONF}.disabled" ]; then
        STATUS="${RED}LOCKED${RESET}"
    elif [ -f "${NGINX_CONF}.disabled" ]; then
        STATUS="${YELLOW}OFF${RESET}"
    elif [ -f "$NGINX_CONF" ]; then
        STATUS="${GREEN}ON${RESET}"
    else
        STATUS="${RED}NO CONF${RESET}"
    fi

    # ===== WORDPRESS =====
    if [ -f "$d/public_html/wp-config.php" ]; then
        WP="${GREEN}Yes${RESET}"
    else
        WP="${YELLOW}No${RESET}"
    fi

    # ===== SSL =====
    [ "$SSL" = "enabled" ] && SSL_D="${GREEN}ON${RESET}" || SSL_D="${RED}OFF${RESET}"

    SIZE=${sizes[${d%/}]:--}
    ((TOTAL+=1))
    sp_table_row "$DOMAIN" "${CREATED:--}" "${PHP_VER:--}" "$SSL_D" "$STATUS" "$WP" "$SIZE"
done

if (( TOTAL > 0 || SP_TABLE_STACKED )); then sp_border '├' '┤'; fi
sp_row "  Total domains  $TOTAL    Total disk  ${sizes[$DOMAINS_ROOT]:--}"
sp_table_footer
sp_pause
