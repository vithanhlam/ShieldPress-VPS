#!/bin/bash

SP_GREEN="${SP_GREEN:-\e[32m}"
SP_RED="${SP_RED:-\e[31m}"
SP_YELLOW="${SP_YELLOW:-\e[33m}"
SP_CYAN="${SP_CYAN:-\e[36m}"
SP_BLUE="${SP_BLUE:-\e[34m}"
SP_MAGENTA="${SP_MAGENTA:-\e[35m}"
SP_WHITE="${SP_WHITE:-\e[97m}"
SP_BOLD="${SP_BOLD:-\e[1m}"
SP_DIM="${SP_DIM:-\e[2m}"
SP_RESET="${SP_RESET:-\e[0m}"

sp_width(){
    width=${COLUMNS:-78}
    [[ $width =~ ^[0-9]+$ ]] || width=78
    (( width > 78 )) && width=78
    (( width < 20 )) && width=20
    return 0
}

sp_border(){
    local width fill
    sp_width
    printf -v fill '%*s' "$((width - 2))" ''
    printf "${SP_CYAN}%s%s%s${SP_RESET}\n" "$1" "${fill// /─}" "$2"
}

sp_hr(){ sp_border '╰' '╯'; }

sp_row(){
    local text="$1" visible="$1" width padding
    local escape=$'\033''\[[0-9;]*m'
    sp_width
    while [[ $visible =~ $escape ]]; do
        visible=${visible/"${BASH_REMATCH[0]}"/}
    done
    padding=$((width - 2 - ${#visible}))
    if (( padding < 0 )); then
        while IFS= read -r line; do
            sp_row "$line"
        done < <(printf '%s\n' "$visible" | fold -s -w "$((width - 2))")
        return
    fi
    printf "${SP_CYAN}│${SP_RESET}%s%*s${SP_CYAN}│${SP_RESET}\n" "$text" "$padding" ''
}

sp_panel(){
    local line
    sp_border '╭' '╮'
    while IFS= read -r line; do
        if [[ $line == *"├"*"┤"* ]]; then
            printf "%s\n" "$line"
        else
            sp_row "$line"
        fi
    done
    sp_hr
}

# A zero-width column takes the remaining space. Long cells continue on the
# next line, while narrow terminals show one labelled field per line.
sp_table_header(){
    local width spec index=0 remaining flexible=0
    sp_width
    remaining=$((width - 4))
    SP_TABLE_LABELS=()
    SP_TABLE_WIDTHS=()
    for spec in "$@"; do
        SP_TABLE_LABELS+=("${spec#*:}")
        SP_TABLE_WIDTHS+=("${spec%%:*}")
        if [[ ${spec%%:*} == 0 ]]; then
            flexible=$index
        fi
        remaining=$((remaining - ${spec%%:*} - 1))
        ((index+=1))
    done
    SP_TABLE_WIDTHS[flexible]=$((remaining + 1))
    SP_TABLE_STACKED=0
    SP_TABLE_ROWS=0
    sp_border '╭' '╮'
    if (( remaining < 11 )); then
        SP_TABLE_STACKED=1
        return
    fi
    sp_table_row "${SP_TABLE_LABELS[@]}"
    sp_border '├' '┤'
}

sp_table_row(){
    local -a values=() colors=()
    local index=0 value color line part size offset=0 more=1
    local style='^(\\e|\\033|'"$'\033'"')\[([0-9;]+)m(.*)(\\e|\\033|'"$'\033'"')\[0m$'
    for value in "$@"; do
        color=""
        if [[ $value =~ $style ]]; then
            printf -v color '\033[%sm' "${BASH_REMATCH[2]}"
            value=${BASH_REMATCH[3]}
        fi
        value=${value//[[:cntrl:]]/ }
        values+=("${value:--}")
        colors+=("$color")
    done
    if (( SP_TABLE_STACKED )); then
        if (( SP_TABLE_ROWS )); then sp_border '├' '┤'; fi
        for index in "${!values[@]}"; do
            sp_row " ${SP_TABLE_LABELS[index]}  ${colors[index]}${values[index]}"$'\033[0m'
        done
    else
        while (( more )); do
            line=" "
            more=0
            for index in "${!values[@]}"; do
                size=${SP_TABLE_WIDTHS[index]}
                part=${values[index]:offset*size:size}
                if (( ${#values[index]} > (offset + 1) * size )); then more=1; fi
                printf -v value '%*s' "$((size - ${#part}))" ''
                if [[ -n ${colors[index]} ]]; then
                    line+="${colors[index]}$part"$'\033[0m'
                else
                    line+="$part"
                fi
                line+="$value "
            done
            if (( !SP_TABLE_ROWS )); then
                printf -v line "${SP_BOLD}${SP_CYAN}%s${SP_RESET}" "$line"
            fi
            sp_row "$line"
            ((offset+=1))
        done
    fi
    ((SP_TABLE_ROWS+=1))
}

sp_table_footer(){ sp_hr; }

sp_header(){
    local title="$1" subtitle="${2:-ShieldPress VPS}" line width
    sp_width
    sp_border '╭' '╮'
    if [[ $width == 78 && ${#title} -le 42 && ${#subtitle} -le 31 ]]; then
        printf -v line " ${SP_BOLD}${SP_WHITE}%-42s${SP_RESET} ${SP_DIM}%-31s${SP_RESET}" "$title" "$subtitle"
        sp_row "$line"
    else
        sp_row " $title"
        sp_row " $subtitle"
    fi
    sp_hr
}

sp_section(){
    sp_row "$(printf " ${SP_BOLD}%s${SP_RESET}" "$1")"
}

sp_button(){
    local num="$1" label="$2" color
    if [[ ${4:-} != append ]]; then
        local button
    fi
    local color_name="${3:-cyan}"
    case "$color_name" in
        red|danger) color="$SP_RED" ;;
        yellow|warn) color="$SP_YELLOW" ;;
        green|ok) color="$SP_GREEN" ;;
        blue) color="$SP_BLUE" ;;
        magenta) color="$SP_MAGENTA" ;;
        cyan) color="$SP_CYAN" ;;
        white) color="$SP_WHITE" ;;
        *) color="$SP_CYAN" ;;
    esac
    printf -v button "${color}[%2s]${SP_RESET} %-29s" "$num" "$label"
    if [[ ${4:-} != append ]]; then
        printf '%s' "$button"
    fi
}

# Record menu selections only. Never include command arguments, form input,
# credentials or log search terms. Use a root-only file outside web-owned logs.
sp_audit_selection(){
    local menu="$1" option="$2" action="$3" actor="${SUDO_USER:-${USER:-root}}"
    [[ $EUID == 0 && $option =~ ^[1-9][0-9]?$ ]] || return 0
    [[ ! -f ${ETC_DIR:-/etc/shieldpress}/root-activity.disabled ]] || return 0
    [[ $menu =~ ^[a-zA-Z0-9._-]+$ && $actor =~ ^[a-zA-Z0-9._-]+$ ]] || return 0
    [[ $action =~ ^[a-zA-Z0-9[:space:].,/_+-]+$ ]] || action="Menu selection"
    local record="user=$actor menu=$menu option=$option selected=${action:0:80}"
    local audit_file=/var/log/shieldpress-menu.log
    if [[ ! -L $audit_file && ( ! -e $audit_file || ( -f $audit_file && -O $audit_file ) ) ]]; then
        (umask 077
         printf '%(%Y-%m-%d %H:%M:%S%z)T %s\n' -1 "$record" >> "$audit_file"
        ) 2>/dev/null || sp_warn "Unable to save menu activity."
    fi
    logger -p authpriv.info -t shieldpress-menu -- "$record" 2>/dev/null || true
}

sp_menu_grid(){
    declare -gA SP_MENU_ACTIONS=()
    local item num label color rest button row="" i=0 columns=2 width="${COLUMNS:-78}"
    [[ "$width" =~ ^[0-9]+$ ]] || width=78
    [ "$width" -ge 78 ] || columns=1
    for item in "$@"; do
        rest="${item#*|}"
        label="${rest%%|*}"
        [ "${#label}" -le 29 ] || columns=1
    done
    sp_border '╭' '╮'
    for item in "$@"; do
        num="${item%%|*}"
        rest="${item#*|}"
        label="${rest%%|*}"
        color="${rest##*|}"
        [ "$color" = "$label" ] && color="cyan"
        if [[ $num == 0 ]]; then
            [[ -z $row ]] || sp_row " $row"
            row=""
            printf -v button " ${SP_BOLD}${SP_YELLOW}[ 0]${SP_RESET} %s" "$label"
            sp_row "$button"
            continue
        fi
        if [[ $num =~ ^[1-9][0-9]?$ ]]; then SP_MENU_ACTIONS[$num]=$label; fi
        sp_button "$num" "$label" "$color" append
        row+="$button"
        i=$((i + 1))
        if (( i % columns == 0 )); then
            sp_row " $row"
            row=""
        fi
    done
    [[ -z $row ]] || sp_row " $row"
    sp_hr
}

sp_prompt(){
    local sp_selection
    while true; do
        printf "${SP_CYAN}›${SP_RESET} Select: " >&2
        IFS= read -r sp_selection || sp_selection=0
        sp_selection="${sp_selection#"${sp_selection%%[![:space:]]*}"}"
        sp_selection="${sp_selection%"${sp_selection##*[![:space:]]}"}"
        [[ -n $sp_selection || ${2:-} == allow-empty ]] && break
    done
    printf -v "$1" '%s' "$sp_selection"
    if [[ ${BASH_SOURCE[1]##*/} != view-logs.sh && $sp_selection =~ ^[1-9][0-9]?$ && -n ${SP_MENU_ACTIONS[$sp_selection]:-} ]]; then
        sp_audit_selection "${BASH_SOURCE[1]##*/}" "$sp_selection" "${SP_MENU_ACTIONS[$sp_selection]}"
    fi
    unset SP_MENU_ACTIONS
}

sp_invalid(){
    echo -e "${SP_RED}[FAIL]${SP_RESET} Invalid option"

}

# =====================================================
# Shared building blocks for consistent screens.
# Keep the 78-column width of sp_hr.
# =====================================================

sp_rule(){
    echo -e "  ${SP_DIM}──────────────────────────────────────────────────────────────────────────${SP_RESET}"
}

# Section title inside a screen: "▸ TITLE" with a rule underneath.
sp_title(){
    echo ""
    echo -e "  ${SP_BOLD}${SP_CYAN}▸ ${1^^}${SP_RESET}"
    sp_rule
}

sp_ok(){   echo -e "  ${SP_GREEN}✔${SP_RESET} $*"; }
sp_fail(){ echo -e "  ${SP_RED}✖${SP_RESET} $*"; }
sp_warn(){ echo -e "  ${SP_YELLOW}⚠${SP_RESET} $*"; }
sp_info(){ echo -e "  ${SP_CYAN}ℹ${SP_RESET} $*"; }
sp_skip(){ echo -e "  ${SP_DIM}– $*${SP_RESET}"; }

sp_pause(){
    echo ""
    read -r -p "  Press Enter to continue..." _ || true
}

# Numbered picker that always offers [0] Back and re-asks on invalid input.
# Usage: sp_pick "Title" item1 item2 ...   -> SP_PICK=1..n, returns 1 on Back.
sp_pick(){
    local title="$1" n choice i=1 item
    shift
    n=$#
    SP_PICK=""
    if [ "$n" -eq 0 ]; then
        sp_warn "Nothing to select."
        return 1
    fi
    sp_border "╭" "╮"
    sp_section "$title"
    for item in "$@"; do
        sp_row "$(printf " ${SP_CYAN}[%2d]${SP_RESET} %s" "$i" "$item")"
        i=$((i + 1))
    done
    sp_row "$(printf " ${SP_YELLOW}[ 0]${SP_RESET} Back")"
    sp_hr
    while true; do
        sp_prompt choice allow-empty
        case "$choice" in
            0|"") return 1 ;;
        esac
        if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 1 ] && [ "$choice" -le "$n" ]; then
            SP_PICK="$choice"
            return 0
        fi
        sp_fail "Enter a number from 0 to $n."
    done
}

# Pick a managed domain. Sets SP_PICK_DOMAIN and SP_PICK_PATH (no trailing slash).
sp_pick_domain(){
    local root="${DOMAINS_ROOT:-/home/domains}" d name
    local -a names=() paths=()
    for d in "$root"/*/; do
        [ -f "$d/config/domain.env" ] || continue
        name=$(sed -n 's/^DOMAIN=//p' "$d/config/domain.env" | head -1 | tr -d '[:space:]"'"'")
        [ -n "$name" ] || continue
        names+=("$name")
        paths+=("${d%/}")
    done
    SP_PICK_DOMAIN=""
    SP_PICK_PATH=""
    if [ "${#names[@]}" -eq 0 ]; then
        sp_warn "No domains found. Add one from Domain Manager first."
        return 1
    fi
    sp_pick "${1:-Select domain}" "${names[@]}" || return 1
    SP_PICK_DOMAIN="${names[$((SP_PICK - 1))]}"
    SP_PICK_PATH="${paths[$((SP_PICK - 1))]}"
}
