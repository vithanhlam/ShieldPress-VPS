#!/bin/bash
# The viewer only opens known log sources. Search input stays in this session.
sp_log_file_picker(){
    local title="$1" file
    shift
    local -a files=() labels=()
    for file in "$@"; do
        [[ -f $file && ! -L $file ]] || continue
        files+=("$file")
        labels+=("${file##*/}")
        if [[ $file == */php-fpm/error.log ]]; then
            labels[-1]="${file#*/remi/}"
            labels[-1]="${labels[-1]%%/*} error.log"
        fi
    done
    if (( !${#files[@]} )); then
        sp_warn "No matching log files found."
        sp_pause
        return 1
    fi
    if (( ${#files[@]} > 1 )); then
        sp_pick "$title" "${labels[@]}" || return 1
    else
        SP_PICK=1
    fi
    source_path=${files[SP_PICK-1]}
}

sp_log_domain(){
    sp_pick_domain "Select domain" || return 1
    [[ ! -L $SP_PICK_PATH && ! -L $SP_PICK_PATH/logs ]] || return 1
    sp_pick "Nginx logs" "Access log" "Error log" || return 1
    local name=access.log
    if (( SP_PICK == 2 )); then name=error.log; fi
    source_path="$SP_PICK_PATH/logs/$name"
    if [[ ! -f $source_path ]]; then
        source_path="/var/log/nginx/domains/${SP_PICK_PATH##*/}/$name"
    fi
}

sp_log_read(){
    local mode="$1" limit="$2" filter="$3"
    clear
    sp_header "$source_label" "Up to $limit entries"
    sp_row "  $source_path"
    if [[ $source_path == */ssh-access/*.tsv ]]; then
        sp_info "SSH history updates every two minutes."
    fi
    if [[ -n $filter ]]; then
        sp_info "Literal search in the last 2,000 lines"
    fi
    printf '%s\n' "$filter" | python3 "$BASE_DIR/modules/tools/log-reader.py" "$mode" "$limit" "$source_path"
    if [[ $mode != live || $? != 0 ]]; then sp_pause; fi
}

sp_log_screen(){
    local source_label="$1" source_path="$2" action filter
    while true; do
        clear
        sp_header "$source_label" "Log viewer"
        sp_row "  $source_path"
        sp_menu_grid \
            "1|Last 50 lines|cyan" "2|Last 200 lines|cyan" \
            "3|Search recent entries|yellow" "4|Follow live|green" \
            "0|Back|white"
        sp_prompt action
        case $action in
            1) sp_log_read snapshot 50 "" ;;
            2) sp_log_read snapshot 200 "" ;;
            3)
                read -r -p "Search text (Enter to cancel): " filter || return 0
                [[ -n $filter ]] && sp_log_read snapshot 50 "$filter"
                ;;
            4) sp_log_read live 20 "" ;;
            0) return 0 ;;
            *) sp_invalid ;;
        esac
    done
}

sp_server_recording(){
    local script="$BASE_DIR/modules/security/server-activity.sh" action answer limit
    while true; do
        clear
        sp_header "Server recording" "SSH and auditd"
        bash "$script" --status | sp_panel
        sp_menu_grid "1|Enable commands and files|green" "2|Disable commands and files|yellow" \
            "3|Enable root activity|green" "4|Disable root activity|yellow" \
            "5|Set log size limit|cyan" "0|Back|white"
        sp_prompt action
        case $action in
            0) return 0 ;;
            1|2)
                sp_info "Records interactive SSH Bash commands and file changes from login sessions."
                sp_warn "Commands may contain sensitive data. Changes apply to new SSH sessions."
                read -r -p "Apply this setting? [y/N]: " answer || return 0
                [[ $answer == [Yy] ]] || continue
                if [[ $action == 1 ]]; then
                    bash "$script" --enable
                else
                    bash "$script" --disable
                fi
                sp_pause
                ;;
            3|4)
                sp_info "Root menu, SSH history and file events. Existing records are kept."
                sp_info "System authentication and service logs remain independent."
                read -r -p "Apply this setting? [y/N]: " answer || return 0
                [[ $answer == [Yy] ]] || continue
                if [[ $action == 3 ]]; then
                    bash "$script" --root-on
                else
                    bash "$script" --root-off
                fi
                sp_pause
                ;;
            5)
                sp_info "Menu log rotation and each SSH history file. Oldest entries expire first."
                read -r -p "Size in MiB [1-100, 0 to cancel]: " limit || return 0
                [[ $limit == 0 || -z $limit ]] && continue
                bash "$script" --limit "$limit"
                sp_pause
                ;;
            *) sp_invalid ;;
        esac
    done
}

view_logs(){
    local selection source_path source_label file
    while true; do
        clear
        sp_header "View Logs" "Tools & Utilities"
        sp_menu_grid \
            "1|Nginx access|cyan" "2|Nginx errors|red" \
            "3|PHP-FPM errors|red" "4|MariaDB|blue" \
            "5|ShieldPress tools|cyan" "6|Domain Nginx logs|green" \
            "7|Menu activity|magenta" "8|ShieldPress logs|cyan" \
            "9|PHP slow requests|yellow" "10|System warnings|yellow" \
            "11|SSH logins|green" "12|SSH commands|magenta" \
            "13|File changes and uploads|yellow" "14|SSH connection events|cyan" \
            "15|Server recording|blue" "0|Back|white"
        sp_prompt selection
        case $selection in
            1) source_label="Nginx access"; source_path=/var/log/nginx/access.log ;;
            2) source_label="Nginx errors"; source_path=/var/log/nginx/error.log ;;
            3)
                source_label="PHP-FPM errors"
                sp_log_file_picker "$source_label" /var/opt/remi/php*/log/php-fpm/error.log \
                    /var/log/php-fpm/error.log /var/log/php-fpm.log || continue
                ;;
            4)
                source_label="MariaDB"
                source_path=journal:mariadb
                for file in /var/log/mariadb/mariadb.log /var/log/mysql/mysqld.log /var/lib/mysql/*.err; do
                    if [[ -f $file && ! -L $file ]]; then source_path=$file; break; fi
                done
                ;;
            5) source_label="ShieldPress tools"; source_path="$LOG_FILE" ;;
            6) source_label="Domain Nginx logs"; sp_log_domain || continue ;;
            7)
                source_label="Menu activity"
                source_path=/var/log/shieldpress-menu.log
                if [[ ! -f $source_path ]]; then source_path=journal:shieldpress-menu; fi
                ;;
            8) source_label="ShieldPress logs"; sp_log_file_picker "$source_label" "$LOG_DIR"/*.log || continue ;;
            9) source_label="PHP slow requests"; sp_log_file_picker "$source_label" "$LOG_DIR_PHP_SLOW"/*.log || continue ;;
            10) source_label="System warnings"; source_path=journal:warnings ;;
            11) source_label="SSH logins"; source_path="$DATA_DIR/ssh-access/logins.tsv" ;;
            12) source_label="SSH commands"; source_path="$DATA_DIR/ssh-access/commands.tsv" ;;
            13) source_label="File changes and uploads"; source_path=/var/log/audit/audit.log ;;
            14) source_label="SSH connection events"; source_path=journal:ssh ;;
            15) sp_server_recording; continue ;;
            0) return 0 ;;
            *) sp_invalid; continue ;;
        esac
        if [[ $selection == 13 && ! -f /etc/audit/rules.d/72-shieldpress-files.rules ]]; then
            sp_warn "File recording is disabled. Enable it under Server recording."
            sp_pause
        fi
        if [[ $selection == 12 && ! -f /etc/profile.d/zz-shieldpress-ssh-audit.sh ]]; then
            sp_warn "SSH command recording is disabled. Existing history is still available."
            sp_pause
        fi
        if [[ $source_path != journal:* && ! -f $source_path ]]; then
            sp_warn "Log unavailable: $source_path"
            sp_pause
            continue
        fi
        sp_log_screen "$source_label" "$source_path"
    done
}
