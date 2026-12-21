#!/bin/bash

BASE_DIR="/opt/shieldpress"
source "$BASE_DIR/core/paths.sh"
source "$BASE_DIR/core/ui.sh"
source "$BASE_DIR/modules/helpers/task-progress.sh"
BACKUP_DIR="$BACKUP_GLOBAL_DIR"

pause(){ echo ""; read -r -p "Press Enter..."; }

# =================================================
# REPORTS (read-only; rendered by disk-report.py)
# =================================================

REPORT="$BASE_DIR/modules/disk/disk-report.py"
export DATA_DIR

report_header(){
    clear
    sp_header "$1" "Disk Manager"
}

disk_overview(){
    report_header "Disk Usage Overview"
    python3 -I "$REPORT" overview --domains "$DOMAINS_ROOT" --base "$BASE_DIR" --backups "$BACKUP_DIR"
}

top_files_domain(){
    source "$BASE_DIR/modules/domain/helpers.sh"
    select_domain || return
    local site="$DOMAIN_PATH/public_html"
    [ -d "$site" ] || site="$DOMAIN_PATH"
    report_header "Largest Files: $SELECTED_DOMAIN"
    python3 -I "$REPORT" files "$site" --label "$SELECTED_DOMAIN"
}

top_files_all(){
    report_header "Largest Files: All Domains"
    python3 -I "$REPORT" files "$DOMAINS_ROOT" --all
}

backup_size(){
    report_header "Backup Storage"
    python3 -I "$REPORT" backups "$BACKUP_DIR" --logs "$LOG_DIR" --data "$DATA_DIR" --base "$BASE_DIR"
}

# =================================================
# MENU
# =================================================

application_cleanup(){
    report_header "Clean Application Cache"
    local script="$BASE_DIR/modules/disk/application-cleanup.py" confirm
    echo "Scanning regenerable application caches and old rotated logs..."
    mkdir -p "$DATA_DIR/application-cleanup" || return 1
    run_with_loading "Scan application caches" "$DATA_DIR/application-cleanup/scan-duration" 30 python3 -I "$script" report --domains "$DOMAINS_ROOT" --state "$DATA_DIR/application-cleanup" || echo "[WARN] Some cache locations could not be scanned."
    echo ""
    read -r -p "Clean eligible files for all Node.js, Next.js and Laravel websites? [y/N]: " confirm || return
    [[ "$confirm" =~ ^[Yy]$ ]] || return 0
    echo "Cleaning application cache..."
    run_with_loading "Clean application caches" "$DATA_DIR/application-cleanup/clean-duration" 60 python3 -I "$script" clean --domains "$DOMAINS_ROOT" --state "$DATA_DIR/application-cleanup"
}

log_cleanup(){
    report_header "Clean Application Logs"
    local script="$BASE_DIR/modules/disk/application-cleanup.py" confirm
    mkdir -p "$DATA_DIR/application-cleanup" || return 1
    run_with_loading "Scan application logs" "$DATA_DIR/application-cleanup/log-scan-duration" 30 python3 -I "$script" report --logs-only --domains "$DOMAINS_ROOT" --state "$DATA_DIR/application-cleanup" || echo "[WARN] Some log locations could not be scanned."
    read -r -p "Rotate oversized logs and remove old log archives? [y/N]: " confirm || return
    [[ "$confirm" =~ ^[Yy]$ ]] || return 0
    run_with_loading "Clean application logs" "$DATA_DIR/application-cleanup/log-clean-duration" 60 python3 -I "$script" clean --logs-only --domains "$DOMAINS_ROOT" --state "$DATA_DIR/application-cleanup"
}

while true; do
    clear
    sp_header "Disk Manager" "Storage & file analysis"
    sp_menu_grid \
        "1|Disk Usage Overview|cyan" \
        "2|Top Files (Single Domain)|blue" \
        "3|Top Files (All Domains)|blue" \
        "4|Backup Storage Size|yellow" \
        "5|Clean Application Cache|green" \
        "6|Clean Application Logs|yellow" \
        "0|Back|white"
    sp_prompt opt

    case $opt in
        1) disk_overview ;;
        2) top_files_domain ;;
        3) top_files_all ;;
        4) backup_size ;;
        5) application_cleanup ;;
        6) log_cleanup ;;
        0) break ;;
        *) sp_invalid; continue ;;
    esac

    pause
done
