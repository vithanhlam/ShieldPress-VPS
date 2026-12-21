#!/bin/bash
# Install the periodic cleanup for fresh and upgraded installations.
set -euo pipefail
BASE_DIR="${BASE_DIR:-/opt/shieldpress}"
source "$BASE_DIR/core/paths.sh"
CRON_FILE="${SP_CLEANUP_CRON_FILE:-/etc/cron.d/shieldpress-application-cleanup}"
[ -f "$BASE_DIR/modules/disk/application-cleanup.py" ]
install -d -m 700 "$DATA_DIR/application-cleanup"
mkdir -p "$LOG_DIR"
install_logrotate_config
# Write through a temporary file so crond never reads a partial schedule.
tmp=$(mktemp "${CRON_FILE}.XXXXXX")
trap 'rm -f -- "$tmp"' EXIT
printf '# ShieldPress application cache cleanup\n*/10 * * * * root /usr/bin/python3 -I "%s/modules/disk/application-cleanup.py" auto --domains "%s" --state "%s/application-cleanup" >> "%s/application-cleanup.log" 2>&1\n' \
    "$BASE_DIR" "$DOMAINS_ROOT" "$DATA_DIR" "$LOG_DIR" > "$tmp"
if command -v logrotate >/dev/null 2>&1; then
    printf '*/10 * * * * root %s "%s" >> "%s/application-cleanup.log" 2>&1\n' \
        "$(command -v logrotate)" "${SP_LOGROTATE_SHIELDPRESS:-/etc/logrotate.d/shieldpress}" "$LOG_DIR" >> "$tmp"
else
    printf '[WARN] logrotate is unavailable; system log rotation remains pending.\n' >&2
fi
chmod 644 "$tmp"
chown root:root "$tmp"
mv -fT "$tmp" "$CRON_FILE"
systemctl enable --now crond
printf '[OK] Application cleanup scheduled every 10 minutes.\n'
