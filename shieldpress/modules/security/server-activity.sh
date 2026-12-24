#!/bin/bash
# Track writes from login sessions, including SFTP and SCP. Do not audit all
# exec arguments or file reads. Never flush another administrator's rules.
set -u
BASE_DIR="${BASE_DIR:-/opt/shieldpress}"
source "$BASE_DIR/core/paths.sh"
ROOT_DISABLED="$ETC_DIR/root-activity.disabled"
RULES=/etc/audit/rules.d/72-shieldpress-files.rules
KEY=shieldpress-files
SSH_MODULE="$BASE_DIR/modules/security/ssh-access.sh"

change_rules(){
    local operation="$1" line
    local -a rule
    while IFS= read -r line; do
        [[ $line == "-a always,exit -F arch="*"-F key=$KEY" ]] || continue
        read -r -a rule <<< "$line"
        rule[0]="$operation"
        auditctl "${rule[@]}" >/dev/null || return 1
    done < "$2"
}

enable_files(){
    local path arch tmp root_filter=""
    [[ ! -f $ROOT_DISABLED ]] || root_filter=" -F auid!=0 -F euid!=0"
    local -a architectures=(b64)
    command -v auditctl >/dev/null && systemctl is-active --quiet auditd || {
        echo "[FAIL] Install and start auditd before enabling file activity."
        return 1
    }
    [[ $(auditctl -s | awk '$1=="enabled" {print $2}') == 1 ]] || {
        echo "[FAIL] Audit rules are disabled or locked."
        return 1
    }
    if [[ -e $RULES ]]; then
        if auditctl -l | grep -q "key=$KEY"; then
            echo "[OK] File activity is already enabled."
            return 0
        fi
        change_rules -a "$RULES" || return 1
        return 0
    fi
    if auditctl -l | grep -q "key=$KEY"; then
        echo "[FAIL] Existing file activity rules require review."
        return 1
    fi
    [[ $(uname -m) == x86_64 ]] && architectures+=(b32)
    tmp=$(mktemp /etc/audit/rules.d/.shieldpress-files.XXXXXX) || return 1
    for arch in "${architectures[@]}"; do
        for path in /etc /opt /home /root /usr/local /var/www /var/spool/cron /tmp; do
            [[ -d $path ]] || continue
            printf '%s\n' "-a always,exit -F arch=$arch -F dir=$path -F perm=wa -F auid!=unset$root_filter -F key=$KEY"
        done
    done > "$tmp"
    if ! change_rules -a "$tmp" || ! mv "$tmp" "$RULES"; then
        change_rules -d "$tmp" 2>/dev/null || true
        rm -f "$tmp"
        echo "[FAIL] File activity rules could not be installed."
        return 1
    fi
    if command -v augenrules >/dev/null; then
        augenrules >/dev/null || return 1
    fi
    echo "[OK] File activity enabled for authenticated sessions."
}

set_root_recording(){
    local state="$1" next old
    if [[ $state == off && -f $ROOT_DISABLED || $state == on && ! -f $ROOT_DISABLED ]]; then
        return 0
    fi
    if [[ -f /etc/profile.d/zz-shieldpress-ssh-audit.sh ]]; then
        bash "$SSH_MODULE" --refresh-activity || return 1
    fi
    if [[ $state == on && -f $DATA_DIR/ssh-access/logins.tsv ]]; then
        bash "$SSH_MODULE" --collect || return 1
    fi
    if [[ -f $RULES ]]; then
        next=$(mktemp "${RULES}.new.XXXXXX") || return 1
        old=$(mktemp "${RULES}.old.XXXXXX") || return 1
        cp "$RULES" "$old" || return 1
        if [[ $state == off ]]; then
            sed 's/ -F key=shieldpress-files/ -F auid!=0 -F euid!=0 -F key=shieldpress-files/' "$old" > "$next"
        else
            sed 's/ -F auid!=0 -F euid!=0//' "$old" > "$next"
        fi
        if ! change_rules -a "$next"; then
            change_rules -d "$next" 2>/dev/null || true
            rm -f "$old" "$next"
            return 1
        fi
        if ! change_rules -d "$old" || ! mv "$next" "$RULES"; then
            change_rules -a "$old" 2>/dev/null || true
            change_rules -d "$next" 2>/dev/null || true
            rm -f "$old" "$next"
            return 1
        fi
        rm -f "$old"
        if command -v augenrules >/dev/null; then augenrules >/dev/null || return 1; fi
    fi
    if [[ $state == off ]]; then
        touch "$ROOT_DISABLED" || return 1
    else
        rm -f "$ROOT_DISABLED" || return 1
    fi
    echo "[OK] Root activity recording: $state"
}

set_limit(){
    local limit="$1" tmp
    [[ $limit =~ ^([1-9]|[1-9][0-9]|100)$ ]] || {
        echo "[FAIL] Enter a size from 1 to 100 MiB."
        return 1
    }
    tmp=$(mktemp "$ETC_DIR/.activity-limit.XXXXXX") || return 1
    printf '%s\n' "$limit" > "$tmp" && mv "$tmp" "$ETC_DIR/activity-limit-mb" || return 1
    install_menu_audit_rotation || return 1
    if [[ -f $DATA_DIR/ssh-access/commands.tsv || -f $DATA_DIR/ssh-access/logins.tsv ]]; then
        bash "$SSH_MODULE" --collect || return 1
    fi
    echo "[OK] Menu rotation and SSH history limit: $limit MiB per file."
}

if [[ ${1:-} != --status ]]; then
    [[ $EUID == 0 ]] || exit 1
    mkdir -p "$ETC_DIR" || exit 1
    exec 9>"$ETC_DIR/server-activity.lock" || exit 1
    flock -x 9 || exit 1
fi

case "${1:-}" in
    --enable)
        enable_files || exit 1
        bash "$SSH_MODULE" --enable-activity || exit 1
        ;;
    --disable)
        if [[ -f $RULES ]]; then
            change_rules -d "$RULES" || exit 1
            rm -f "$RULES" || exit 1
            if command -v augenrules >/dev/null; then augenrules >/dev/null || exit 1; fi
        fi
        bash "$SSH_MODULE" --disable-activity
        ;;
    --root-on) set_root_recording on ;;
    --root-off) set_root_recording off ;;
    --limit) set_limit "${2:-}" ;;
    --status)
        if [[ -f $ROOT_DISABLED ]]; then
            echo "  Root activity             : disabled"
        else
            echo "  Root activity             : enabled"
        fi
        echo "  Menu and SSH file limit   : $(sp_activity_limit_mb) MiB"
        bash "$SSH_MODULE" --status
        if auditctl -l 2>/dev/null | grep -q "key=$KEY"; then
            echo "  File activity             : enabled"
        else
            echo "  File activity             : disabled"
        fi
        ;;
    *) echo "Usage: server-activity.sh --enable | --disable | --root-on | --root-off | --limit MiB | --status"; exit 2 ;;
esac
