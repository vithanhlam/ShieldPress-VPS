#!/bin/bash
# =====================================================
# ShieldPress Core - Centralized Path Definitions
# Source this file in every module for consistent paths.
# ALL runtime data lives OUTSIDE /opt/shieldpress.
# /opt/shieldpress contains ONLY source code.
# =====================================================

# --- Source Code (read-only at runtime) ---
BASE_DIR="${BASE_DIR:-/opt/shieldpress}"

# --- Runtime Data ---
VAR_DIR="${VAR_DIR:-/var/shieldpress}"
LOG_DIR="${LOG_DIR:-$VAR_DIR/logs}"
DATA_DIR="${DATA_DIR:-$VAR_DIR/data}"

# --- Per-Domain ---
DOMAINS_ROOT="${DOMAINS_ROOT:-/home/domains}"

# --- Global Backups ---
BACKUP_GLOBAL_DIR="${BACKUP_GLOBAL_DIR:-/home/backup-all}"

# --- Config (secrets, keys - outside source) ---
ETC_DIR="${ETC_DIR:-/etc/shieldpress}"

# --- Sub-directories under LOG_DIR ---
LOG_DIR_PHP_SLOW="$LOG_DIR/php-slow"
LOG_DIR_MALWARE="$LOG_DIR/malware"

# --- Sub-directories under DATA_DIR ---
DATA_DIR_AUTH="$DATA_DIR/auth"
DATA_DIR_LARAVEL_DB="$DATA_DIR/laravel-databases"
DATA_DIR_TMP_BACKUPS="$DATA_DIR/tmp-backups"

# --- Nginx ---
NGINX_CONF_DIR="/etc/nginx/conf.d"
NGINX_AUTH_DIR="/etc/nginx/auth"

# --- Per-Domain Path Helpers ---
# Usage: domain_log_dir "example_com" → /home/domains/example_com/logs
domain_log_dir(){
    echo "$DOMAINS_ROOT/$1/logs"
}

# Usage: domain_backup_dir "example_com" → /home/domains/example_com/backup
domain_backup_dir(){
    echo "$DOMAINS_ROOT/$1/backup"
}

# Resolve the database's current website using literal domain settings.
# Standalone databases use the caller's global backup directory.
database_backup_dir(){
    local engine="$1" database="$2" fallback="$3" env name connection target=""
    for env in "$DOMAINS_ROOT"/*/config/domain.env; do
        [ -f "$env" ] || continue
        name=$(sed -n 's/^DB_NAME=//p' "$env" | head -n1)
        [ "$name" = "$database" ] || continue
        connection=$(sed -n 's/^DB_CONNECTION=//p' "$env" | head -n1)
        case "$engine:${connection:-mysql}" in
            mysql:mysql|mysql:mariadb|pgsql:pgsql|pgsql:postgres|pgsql:postgresql) ;;
            *) continue ;;
        esac
        if [ -n "$target" ]; then
            echo "Database $database is linked to multiple websites. Use Backup Manager to select a domain." >&2
            return 1
        fi
        target="${env%/config/domain.env}/backup/db"
    done
    printf '%s\n' "${target:-$fallback}"
}

# Include existing central PostgreSQL backups and current website backups.
list_postgresql_backup_files(){
    local env name connection directory
    find "$BACKUP_GLOBAL_DIR/laravel-postgresql" -type f -name '*.sql.gz' 2>/dev/null
    for env in "$DOMAINS_ROOT"/*/config/domain.env; do
        [ -f "$env" ] || continue
        connection=$(sed -n 's/^DB_CONNECTION=//p' "$env" | head -n1)
        case "$connection" in pgsql|postgres|postgresql) ;; *) continue ;; esac
        name=$(sed -n 's/^DB_NAME=//p' "$env" | head -n1)
        [ -n "$name" ] || continue
        directory="${env%/config/domain.env}/backup/db"
        find "$directory" -maxdepth 1 -type f -name "${name}_*.sql.gz" 2>/dev/null
    done
    return 0
}

# Usage: global_backup_dir "example_com" → /home/backup-all/example_com
global_backup_dir(){
    echo "$BACKUP_GLOBAL_DIR/$1"
}

# =====================================================
# ENSURE DIRECTORIES EXIST (called once at startup
# or by migrate-paths.sh)
# =====================================================
ensure_shieldpress_dirs(){
    mkdir -p "$LOG_DIR" "$LOG_DIR_PHP_SLOW" "$LOG_DIR_MALWARE" \
             "$DATA_DIR" "$DATA_DIR_AUTH" "$DATA_DIR_LARAVEL_DB" "$DATA_DIR_TMP_BACKUPS" \
             "$BACKUP_GLOBAL_DIR" \
             "$ETC_DIR" 2>/dev/null

    # Set ownership so nginx/php can write logs
    chown root:root "$VAR_DIR" 2>/dev/null
    chmod 755 "$VAR_DIR" "$LOG_DIR" "$DATA_DIR" 2>/dev/null
}

# =====================================================
# LOGROTATE - áp dụng cho log nội bộ ShieldPress
# ($LOG_DIR/*.log ghi liên tục bởi cron: auto-backup,
# auto-repair, ram-auto-optimize...) và log nginx theo
# domain. Không có config này thì log phình to vô hạn.
# Gọi lúc cài đặt (install-stack.sh) VÀ có thể gọi lại
# thủ công (Monitor > Log Rotate) - ghi đè cùng 1 nội dung
# nên an toàn khi gọi nhiều lần.
# =====================================================
sp_activity_limit_mb(){
    local limit=10
    if [[ -f $ETC_DIR/activity-limit-mb ]]; then
        read -r limit < "$ETC_DIR/activity-limit-mb" || limit=10
    fi
    [[ $limit =~ ^([1-9]|[1-9][0-9]|100)$ ]] || limit=10
    printf '%s' "$limit"
}

install_menu_audit_rotation(){
    local limit rotation_file="${SP_MENU_AUDIT_ROTATION:-/etc/logrotate.d/shieldpress-menu}"
    limit=$(sp_activity_limit_mb)
    cat > "$rotation_file" <<EOF
/var/log/shieldpress-menu.log {
    daily
    maxsize ${limit}M
    rotate 7
    compress
    missingok
    notifempty
    create 0600 root root
}
EOF
    if [[ $rotation_file == /etc/logrotate.d/shieldpress-menu ]] && command -v logrotate >/dev/null; then
        printf '*/10 * * * * root %s /etc/logrotate.d/shieldpress-menu\n' "$(command -v logrotate)" \
            > /etc/cron.d/shieldpress-menu-rotation || return 1
        chmod 644 /etc/cron.d/shieldpress-menu-rotation || return 1
    fi
}

install_logrotate_config(){
    if [[ -z ${SP_LOGROTATE_SHIELDPRESS:-} ]]; then install_menu_audit_rotation || return 1; fi
    cat > "${SP_LOGROTATE_SHIELDPRESS:-/etc/logrotate.d/shieldpress}" << EOF
$LOG_DIR/*.log $LOG_DIR_PHP_SLOW/*.log $LOG_DIR_MALWARE/*.log {
    daily
    maxsize 50M
    rotate 14
    compress
    missingok
    notifempty
    copytruncate
}

/var/log/nginx/domains/*/*.log {
    daily
    maxsize 50M
    rotate 30
    compress
    missingok
    notifempty
    copytruncate
    dateext
    dateformat -%Y%m%d-%H%M%S
}
EOF
}

# =====================================================
# BACKWARD COMPATIBILITY SYMLINKS
# Create symlinks from old locations → new locations
# so that un-updated scripts or cron jobs still work.
# =====================================================
create_compat_symlinks(){
    local old_log="$BASE_DIR/logs"
    local old_data="$BASE_DIR/data"
    local old_backup_global="$BASE_DIR/backups-global"

    # /opt/shieldpress/logs → /var/shieldpress/logs
    if [ -d "$old_log" ] && [ ! -L "$old_log" ]; then
        cp -a "$old_log"/. "$LOG_DIR"/ 2>/dev/null || true
        rm -rf "$old_log"
    fi
    [ -L "$old_log" ] || [ -e "$old_log" ] || ln -sfn "$LOG_DIR" "$old_log" 2>/dev/null || true

    # /opt/shieldpress/data → /var/shieldpress/data
    if [ -d "$old_data" ] && [ ! -L "$old_data" ]; then
        cp -a "$old_data"/. "$DATA_DIR"/ 2>/dev/null || true
        rm -rf "$old_data"
    fi
    [ -L "$old_data" ] || [ -e "$old_data" ] || ln -sfn "$DATA_DIR" "$old_data" 2>/dev/null || true

    # /opt/shieldpress/backups-global → /home/backup-all
    if [ -d "$old_backup_global" ] && [ ! -L "$old_backup_global" ]; then
        cp -a "$old_backup_global"/. "$BACKUP_GLOBAL_DIR"/ 2>/dev/null || true
        rm -rf "$old_backup_global"
    fi
    [ -L "$old_backup_global" ] || [ -e "$old_backup_global" ] || ln -sfn "$BACKUP_GLOBAL_DIR" "$old_backup_global" 2>/dev/null || true

    return 0
}

# ==================================================
# SERVICE RESILIENCE (auto-restart sau crash/OOM-kill)
# ==================================================
# Mặc định RHEL/AlmaLinux: mariadb Restart=on-abort (không bắt SIGKILL do
# OOM-killer), postgresql/php-fpm/nginx Restart=no hoàn toàn - 1 lần bị OOM
# kill là service "chết" tới khi admin tự restart tay. Đây là nguyên nhân
# phổ biến khiến PHP/MariaDB/PostgreSQL "hay down" kéo dài dù OOM chỉ xảy ra
# 1 lần. apply_systemd_resilience() ghi drop-in override để service tự
# restart sau crash, có giới hạn số lần thử (tránh restart loop che giấu
# lỗi thật liên tục).
apply_systemd_resilience(){
    local SERVICE="$1"
    local OOM_ADJ="${2:-}"

    # Trả 1 (không phải 0) khi service không tồn tại - để nơi gọi đếm số
    # service THẬT SỰ được áp dụng (patches-menu.sh) không bị đếm khống.
    # Do not use grep -q here: with `set -o pipefail` enabled by the installer,
    # grep can close the pipe as soon as it finds a match and make systemctl
    # exit with SIGPIPE. That turns a valid installed service into a false
    # failure (and aborts the installer under `set -e`).
    if ! systemctl list-unit-files --no-legend "${SERVICE}.service" 2>/dev/null \
        | awk -v unit="${SERVICE}.service" '$1 == unit { found = 1 } END { exit !found }'; then
        return 1
    fi

    local DROPIN_DIR="/etc/systemd/system/${SERVICE}.service.d"
    mkdir -p "$DROPIN_DIR"

    {
        echo "[Service]"
        echo "Restart=on-failure"
        echo "RestartSec=5"
        echo "StartLimitIntervalSec=300"
        echo "StartLimitBurst=5"
        [ -n "$OOM_ADJ" ] && echo "OOMScoreAdjust=${OOM_ADJ}"
    } > "$DROPIN_DIR/shieldpress-resilience.conf"

    systemctl daemon-reload 2>/dev/null || true
}
