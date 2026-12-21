#!/bin/bash

BASE_DIR="/opt/shieldpress"
DOMAIN_MODULE="$BASE_DIR/modules/domain"
DOMAINS_ROOT="/home/domains"

source "$DOMAIN_MODULE/helpers.sh"
source "$BASE_DIR/core/ui.sh"
source "$BASE_DIR/modules/helpers/task-progress.sh"
source "$BASE_DIR/modules/helpers/node-packages.sh"

GREEN="\e[32m"
RED="\e[31m"
YELLOW="\e[33m"
CYAN="\e[36m"
RESET="\e[0m"

ok(){ echo -e "${GREEN}[OK]${RESET} $1"; }
warn(){ echo -e "${YELLOW}[WARN]${RESET} $1"; }
fail(){ echo -e "${RED}[FAIL]${RESET} $1"; }
pause(){ echo ""; read -p "Press Enter..."; }

confirm_action(){
    local prompt="$1"
    echo -e "${RED}WARNING: ${prompt}${RESET}"
    read -p "Continue? [Y/n]: " CONFIRM
    CONFIRM="${CONFIRM:-y}"
    [[ "$CONFIRM" =~ ^[Yy]$ ]] || { warn "Cancelled"; return 1; }
}

# Start Next.js with an explicit CLI port. This avoids package.json scripts
# such as `next start -p 3000` overriding the domain's configured port.
start_pm2_next_app(){
    local pm2_name="$1"
    local next_bin="./node_modules/.bin/next"
    [ -x "$next_bin" ] || next_bin="$(command -v next 2>/dev/null || true)"
    [ -n "$next_bin" ] || return 1
    # Persist the selected launcher in PM2's environment.  A domain can be
    # created before its source is uploaded, in which case its placeholder
    # app.js is initially started.  This marker lets Start/Deploy replace that
    # legacy process once a Next.js package is present instead of merely
    # restarting app.js forever.
    run_pm2 "$pm2_name" SHIELDPRESS_START_MODE=next NEXT_DIST_DIR=.next-release PORT="$NODE_APP_PORT" NODE_ENV=production pm2 start "$next_bin" \
        --name "$pm2_name" --update-env -- start --port "$NODE_APP_PORT" \
        && pm2_persist_startup "$pm2_name"
}

is_nextjs_app(){
    [ -f "$DOMAIN_PATH/public_html/package.json" ] || return 1
    grep -Eq '"next"[[:space:]]*:' "$DOMAIN_PATH/public_html/package.json"
}

# Candidate builds are safe only when the app's Next config uses this
# environment variable for `distDir`. Other Next apps keep the established
# .next build path and rollback behavior.
next_app_supports_dist_dir(){
    local app_root="$DOMAIN_PATH/public_html"
    local config
    for config in "$app_root"/next.config.js "$app_root"/next.config.mjs "$app_root"/next.config.ts "$app_root"/next.config.cjs; do
        [ -f "$config" ] || continue
        grep -q 'NEXT_DIST_DIR' "$config" && return 0
    done
    return 1
}

pm2_app_start_mode(){
    local user="$1"
    local pm2_name="$2"
    run_pm2 "$user" pm2 jlist 2>/dev/null | python3 -c '
import json, sys
name = sys.argv[1]
try:
    for app in json.load(sys.stdin):
        if app.get("name") != name:
            continue
        env = app.get("pm2_env", {})
        value = env.get("SHIELDPRESS_START_MODE")
        if value is None:
            value = env.get("env", {}).get("SHIELDPRESS_START_MODE", "")
        print(value)
        break
except (json.JSONDecodeError, TypeError):
    pass
' "$pm2_name"
}

restart_pm2_app_with_config(){
    local pm2_name="$1"
    local next_dist_dir="${2:-.next-release}"
    # Do not let a PM2 process created for the temporary app.js survive after
    # a Next.js project has been uploaded.  Restarting preserves PM2's old
    # executable, so this is the one intentional replacement path.
    if is_nextjs_app && [ "$(pm2_app_start_mode "$pm2_name" "$pm2_name")" != "next" ]; then
        warn "Replacing legacy PM2 launcher with Next.js for $pm2_name"
        run_pm2 "$pm2_name" pm2 delete "$pm2_name" || return 1
        start_pm2_next_app "$pm2_name" || return 1
        return 0
    fi
    # Repair domains created by older versions: they started a placeholder
    # `node app.js` process, and `pm2 restart` would keep that launcher forever
    # even after the real application (with a start script) was uploaded.
    if ! is_nextjs_app && [ "$(pm2_app_start_mode "$pm2_name" "$pm2_name")" = "node" ] \
        && grep -q '"start"' "$DOMAIN_PATH/public_html/package.json" 2>/dev/null; then
        warn "Replacing placeholder app.js launcher with npm start for $pm2_name"
        run_pm2 "$pm2_name" pm2 delete "$pm2_name" || return 1
        run_pm2 "$pm2_name" SHIELDPRESS_START_MODE=npm PORT="$NODE_APP_PORT" NODE_ENV=production \
            pm2 start npm --name "$pm2_name" --update-env -- start || return 1
        pm2_persist_startup "$pm2_name"
        return 0
    fi
    # Keep the existing PM2 process and its id. The application receives the
    # new environment on restart; a fresh start is only needed when the
    # process does not exist yet.
    if is_nextjs_app; then
        # PM2 reload keeps cluster-mode Next apps serving while workers rotate.
        # PM2 may fall back to restart for fork-mode applications.
        run_pm2 "$pm2_name" NEXT_DIST_DIR="$next_dist_dir" PORT="$NODE_APP_PORT" NODE_ENV=production \
            pm2 reload "$pm2_name" --update-env || return 1
    else
        run_pm2 "$pm2_name" PORT="$NODE_APP_PORT" NODE_ENV=production \
            pm2 restart "$pm2_name" --update-env || return 1
    fi
    run_pm2 "$pm2_name" pm2 save || true
}

ensure_pm2(){
    if ! command -v pm2 >/dev/null 2>&1; then
        echo "PM2 not installed. Installing..."
        npm install -g pm2 || { fail "Failed to install PM2"; return 1; }
        ok "PM2 installed"
    fi
    return 0
}

# Every Node.js domain has its own Linux user (same name as $CLEAN_DOMAIN,
# see domain/helpers.sh:create_linux_user). Run each domain's PM2 daemon and
# app process under that user instead of root: PM2 keys its daemon/socket off
# $HOME (runuser sets $HOME from the target user's passwd entry), so this
# gives every domain its own isolated PM2 instance for free - one domain's
# app can no longer reach another domain's process, and a compromised app
# runs as an unprivileged user instead of root.
run_pm2(){
    local user="$1"; shift
    local home="/home/domains/$user"
    local pm2_home="$home/.pm2"
    local npm_cache="$home/.npm"

    # A PM2 daemon is not re-owned by `runuser`: if an older deployment
    # created this PM2_HOME as root, every later PM2 command silently talks to
    # that root daemon and starts the app as root.  Tear down only this
    # domain's stale daemon so the next invocation creates it as the domain
    # account.  This also prevents root Next.js processes from writing .next.
    local daemon_pid daemon_owner
    daemon_pid=$(cat "$pm2_home/pm2.pid" 2>/dev/null || true)
    if [[ "$daemon_pid" =~ ^[0-9]+$ ]] && kill -0 "$daemon_pid" 2>/dev/null; then
        daemon_owner=$(ps -o user= -p "$daemon_pid" 2>/dev/null | tr -d '[:space:]')
        if [ -n "$daemon_owner" ] && [ "$daemon_owner" != "$user" ]; then
            warn "Replacing PM2 daemon owned by $daemon_owner for $user"
            HOME="$home" PM2_HOME="$pm2_home" pm2 kill >/dev/null 2>&1 || kill "$daemon_pid" 2>/dev/null || true
            sleep 1
        fi
    fi

    # PM2 uses HOME/PM2_HOME for its daemon, sockets, logs and dump file.
    # Prepare these paths before every invocation so a first run can never
    # fall back to /root/.pm2.
    mkdir -p "$pm2_home"
    chown -R "$user:$user" "$pm2_home"
    if [ ! -s "$pm2_home/module_conf.json" ]; then
        printf '{}' > "$pm2_home/module_conf.json"
        chown "$user:$user" "$pm2_home/module_conf.json"
    fi
    # Keep npm's cache explicit as well. Without this, npm can discover a
    # root-owned cache left by an older root PM2/npm deployment and fail with
    # EACCES before it can even write its log.
    runuser -u "$user" -- env HOME="$home" USER="$user" LOGNAME="$user" PM2_HOME="$pm2_home" \
        NPM_CONFIG_CACHE="$npm_cache" PATH="$home/.shieldpress-tools/bin:$PATH" "$@"
}

# Print one PM2 process as fields suitable for the domain overview:
# id|status|restarts|pid|uptime|memory.  The working-directory check prevents
# an unrelated PM2 app with the same name from being reported for this domain.
pm2_app_row(){
    local user="$1"
    local pm2_name="$2"
    local app_root="$3"
    run_pm2 "$user" pm2 jlist 2>/dev/null | python3 -c '
import json, os, sys
name, root = sys.argv[1:]
try:
    for app in json.load(sys.stdin):
        env = app.get("pm2_env", {})
        if app.get("name") == name and os.path.realpath(env.get("pm_cwd", "")) == os.path.realpath(root):
            print("|".join(str(x) for x in (
                app.get("pm_id", "-"), env.get("status", "unknown"),
                env.get("restart_time", 0), app.get("pid", "-"),
                env.get("pm_uptime", 0), app.get("monit", {}).get("memory", 0))))
            break
except (json.JSONDecodeError, TypeError):
    pass
' "$pm2_name" "$app_root"
}

# Older ShieldPress releases placed every app in root's shared PM2 daemon.
# Do not invoke pm2 here unless that daemon is already alive: a status screen
# must not create a new /root/.pm2 daemon just to inspect it.
root_pm2_app_row(){
    local pm2_name="$1"
    local app_root="$2"
    local daemon_pid
    daemon_pid=$(cat /root/.pm2/pm2.pid 2>/dev/null || true)
    [[ "$daemon_pid" =~ ^[0-9]+$ ]] && kill -0 "$daemon_pid" 2>/dev/null || return 0
    pm2 jlist 2>/dev/null | python3 -c '
import json, os, sys
name, root = sys.argv[1:]
try:
    for app in json.load(sys.stdin):
        env = app.get("pm2_env", {})
        if app.get("name") == name and os.path.realpath(env.get("pm_cwd", "")) == os.path.realpath(root):
            print("|".join(str(x) for x in (
                app.get("pm_id", "-"), env.get("status", "unknown"),
                env.get("restart_time", 0), app.get("pid", "-"),
                env.get("pm_uptime", 0), app.get("monit", {}).get("memory", 0))))
            break
except (json.JSONDecodeError, TypeError):
    pass
' "$pm2_name" "$app_root"
}

format_pm2_uptime(){
    local started="$1"
    [[ "$started" =~ ^[0-9]+$ ]] && [ "$started" -gt 0 ] || { echo "-"; return; }
    local elapsed=$(( $(date +%s) - started / 1000 ))
    [ "$elapsed" -lt 0 ] && elapsed=0
    printf '%dd %02dh %02dm' $((elapsed / 86400)) $((elapsed % 86400 / 3600)) $((elapsed % 3600 / 60))
}

format_pm2_memory(){
    local bytes="$1"
    [[ "$bytes" =~ ^[0-9]+$ ]] || { echo "-"; return; }
    printf '%dM' $((bytes / 1024 / 1024))
}

port_is_listening(){
    local port="$1"
    [[ "$port" =~ ^[0-9]+$ ]] || return 1
    ss -ltn 2>/dev/null | grep -qE "(:|\.)${port}[[:space:]]"
}

prepare_root_pm2_for_action(){
    local root_row
    root_row=$(root_pm2_app_row "$CLEAN_DOMAIN" "$DOMAIN_PATH/public_html")
    [ -n "$root_row" ] || return 0

    warn "This domain is still running in root's legacy PM2 daemon (PM2 ID ${root_row%%|*})."
    warn "This action cannot safely use the per-domain PM2 app while root owns port $NODE_APP_PORT."
    echo "The app will be migrated to user $CLEAN_DOMAIN first; it may briefly restart."
    confirm_action "Migrate root PM2 for $DOMAIN before continuing?" || return 1
    command -v python3 >/dev/null 2>&1 || { fail "python3 is required for PM2 migration"; return 1; }
    python3 "$BASE_DIR/modules/nodejs/migrate-root-pm2.py" \
        "$CLEAN_DOMAIN" "$NODE_APP_PORT" "$DOMAIN" --yes || {
            fail "Root PM2 migration failed. Deploy was not started; see the migration output above."
            return 1
        }
}

# Early Node.js releases used the display domain as the PM2 app name (for
# example, `example.com`).  The per-domain manager now consistently uses the
# safe Linux-user name (`example_com`).  Recognise only the exact legacy name
# in this domain's own PM2 daemon and exact project root, then rename it
# before port ownership is checked.  Matching the root prevents a same-named
# app belonging to another domain from ever being adopted.
migrate_legacy_domain_pm2_name(){
    local app_root="$DOMAIN_PATH/public_html"
    local legacy_name="$DOMAIN"
    local legacy_row current_row

    [ "$legacy_name" != "$CLEAN_DOMAIN" ] || return 0

    current_row=$(pm2_app_row "$CLEAN_DOMAIN" "$CLEAN_DOMAIN" "$app_root")
    [ -n "$current_row" ] && return 0

    legacy_row=$(pm2_app_row "$CLEAN_DOMAIN" "$legacy_name" "$app_root")
    [ -n "$legacy_row" ] || return 0

    warn "Migrating legacy PM2 app name '$legacy_name' to '$CLEAN_DOMAIN'"
    run_pm2 "$CLEAN_DOMAIN" PORT="$NODE_APP_PORT" NODE_ENV=production \
        pm2 restart "$legacy_name" --name "$CLEAN_DOMAIN" --update-env || {
            fail "Could not migrate legacy PM2 app name '$legacy_name'"
            return 1
        }
    run_pm2 "$CLEAN_DOMAIN" pm2 save >/dev/null 2>&1 || true
    ok "Migrated PM2 app name to $CLEAN_DOMAIN"
}

selected_pm2_owns_port(){
    local port="$1"
    local row pid status listener_pid parent_pid hops
    row=$(pm2_app_row "$CLEAN_DOMAIN" "$CLEAN_DOMAIN" "$DOMAIN_PATH/public_html")
    [ -n "$row" ] || return 1
    IFS='|' read -r _ status _ pid _ _ <<< "$row"
    [ "$status" = "online" ] && [[ "$pid" =~ ^[0-9]+$ ]] || return 1
    # `pm2 start npm -- start` records npm's PID, while Node is its child and
    # owns the HTTP socket. Walk listener parents so this normal topology is
    # accepted without treating an unrelated service as our application.
    while read -r listener_pid; do
        [ -n "$listener_pid" ] || continue
        parent_pid="$listener_pid"
        for ((hops = 0; hops < 16; hops++)); do
            [ "$parent_pid" = "$pid" ] && return 0
            parent_pid=$(ps -o ppid= -p "$parent_pid" 2>/dev/null | tr -d '[:space:]')
            [[ "$parent_pid" =~ ^[0-9]+$ ]] || break
        done
    done < <(ss -ltnp 2>/dev/null | grep -E "(:|\.)${port}[[:space:]]" | grep -oE 'pid=[0-9]+' | cut -d= -f2)
    return 1
}

# A process on a configured port is only safe to reuse when it is the
# selected domain's online PM2 process. Never guess and kill an unrelated
# service (including another root PM2 application).
assert_node_port_available(){
    local port="${1:-$NODE_APP_PORT}"
    port_is_listening "$port" || return 0
    selected_pm2_owns_port "$port" && return 0
    fail "Port $port is already listening, but not from PM2 app $CLEAN_DOMAIN."
    ss -ltnp 2>/dev/null | grep -E "(:|\.)${port}[[:space:]]" || true
    warn "No process was stopped. Select the owning app, migrate its root PM2 entry, or choose another port."
    return 1
}

node_build_profile(){
    local total_mb="$1" swap_free_mb="$2" cores="$3"
    [[ "$total_mb" =~ ^[0-9]+$ && "$swap_free_mb" =~ ^[0-9]+$ && "$cores" =~ ^[0-9]+$ ]] || return 1
    local ram_mb swap_mb heap_mb cpus=1 timeout=60m
    ram_mb=$((total_mb * 60 / 100))
    [ "$ram_mb" -ge 512 ] || return 1
    # Leave swap for existing services; never create swap or change sysctls.
    swap_mb=$((swap_free_mb - 512))
    [ "$swap_mb" -ge 0 ] || swap_mb=0
    [ "$swap_mb" -le $((ram_mb * 2)) ] || swap_mb=$((ram_mb * 2))
    [ "$swap_mb" -le 4096 ] || swap_mb=4096
    # Keep headroom for native allocations and all worker processes. Allow
    # small hosts to use a limited part of swap for the JavaScript heap.
    local heap_swap_mb="$swap_mb"
    [ "$heap_swap_mb" -le 768 ] || heap_swap_mb=768
    heap_mb=$(((ram_mb * 2 / 3 + heap_swap_mb / 2) / 64 * 64))
    # Large hosts need a larger V8 heap; a fixed 4G cap OOMs big Next.js builds.
    local heap_cap=4096
    if [ "$total_mb" -ge 65536 ]; then heap_cap=16384
    elif [ "$total_mb" -ge 32768 ]; then heap_cap=8192; fi
    [ "$heap_mb" -le "$heap_cap" ] || heap_mb=$heap_cap
    if [ "$total_mb" -lt 3072 ]; then timeout=90m; fi
    if [ "$total_mb" -ge 8192 ]; then cpus=2; fi
    if [ "$total_mb" -ge 16384 ]; then cpus=4; fi
    if [ "$total_mb" -ge 32768 ]; then cpus=8; fi
    if [ "$total_mb" -ge 65536 ]; then cpus=16; fi
    [ "$cpus" -le "$cores" ] || cpus="$cores"
    [ "$cpus" -ge 1 ] || cpus=1
    printf '%s %s %s %s %s\n' "$ram_mb" "$swap_mb" "$heap_mb" "$cpus" "$timeout"
}

# Next 16 defaults to Turbopack for production builds. On small VPSes a
# Turbopack build can stall while compiling, and an interrupted SSH/menu
# session can leave .next/lock behind. Keep the build bounded and use the
# more predictable webpack backend for Next applications.
# Run only after activation and a successful local HTTP readiness check.
# Also removes backups accumulated by older ShieldPress deployments.
cleanup_next_deploy_backups(){
    local app_root="$1" entry name removed=0 pending=0
    [ -d "$app_root" ] && [ ! -L "$app_root" ] || return 1
    for entry in "$app_root"/.next.deploy-backup.* "$app_root"/.next-release.deploy-backup.*; do
        [ -d "$entry" ] && [ ! -L "$entry" ] || continue
        name="${entry##*/}"
        [[ "$name" =~ ^\.next(-release)?\.deploy-backup\.[0-9]+$ ]] || continue
        if rm -rf -- "$entry"; then
            removed=$((removed + 1))
        else
            pending=$((pending + 1))
        fi
    done
    ok "Next.js deploy backup cleanup: $removed removed, $pending pending."
    [ "$pending" -eq 0 ]
}

next_deploy_http_ready(){
    local port="$1" attempt status_code
    for attempt in 1 2 3 4 5; do
        status_code=$(curl -sS -o /dev/null -w '%{http_code}' --connect-timeout 2 --max-time 3 "http://127.0.0.1:$port/" 2>/dev/null) || status_code=000
        # Authenticated apps and apps without a root route can return 4xx.
        [[ "$status_code" =~ ^[234][0-9][0-9]$ ]] && return 0
        [ "$attempt" -eq 5 ] || sleep 2
    done
    return 1
}

# Advisory CVE scan of production dependencies. Never blocks a deploy.
audit_node_dependencies(){
    local sysuser="$1" out rc
    if [ "${NODE_PACKAGE_MANAGER:-npm}" = pnpm ]; then
        out=$(run_pm2 "$sysuser" pnpm audit --prod --audit-level=high 2>&1); rc=$?
        if [ "$rc" -eq 0 ]; then
            ok "pnpm audit: no high/critical vulnerabilities in production dependencies"
        else
            warn "pnpm audit reported vulnerabilities or could not complete; review its output. Deploy continues."
            echo "$out" | tail -n 25
        fi
        return 0
    fi
    out=$(run_pm2 "$sysuser" npm audit --omit=dev --audit-level=high 2>&1); rc=$?
    if [ "$rc" -eq 0 ]; then
        ok "npm audit: no high/critical vulnerabilities in production dependencies"
    elif echo "$out" | grep -qiE "vulnerabilit"; then
        warn "npm audit found high/critical vulnerabilities (CVE) in production dependencies:"
        echo "$out" | tail -n 25
        warn "Review with 'npm audit' and update packages (e.g. 'npm audit fix'). Deploy continues."
    else
        warn "npm audit could not complete (offline or registry unavailable); skipped."
    fi
    return 0
}

# ---- Build diagnostics -------------------------------------------------
# Read one "key value" counter from a cgroup v2 stat file.
node_cg_stat(){
    awk -v k="$2" '$1 == k {print $2; found=1} END {if (!found) print 0}' "$1" 2>/dev/null || echo 0
}

# Print: cpu_usec io_bytes throttled oom_kill swap_bytes
node_build_snapshot(){
    local cg="$1" io
    io=$(awk '{for (i = 2; i <= NF; i++) if ($i ~ /^(rbytes|wbytes)=/) {split($i, a, "="); s += a[2]}} END {print s + 0}' "$cg/io.stat" 2>/dev/null)
    printf '%s %s %s %s %s\n' \
        "$(node_cg_stat "$cg/cpu.stat" usage_usec)" "${io:-0}" \
        "$(node_cg_stat "$cg/cpu.stat" nr_throttled)" \
        "$(node_cg_stat "$cg/memory.events" oom_kill)" \
        "$(cat "$cg/memory.swap.current" 2>/dev/null || echo 0)"
}

# Explain why a build stopped making progress. Evidence goes to stdout.
# Args: cgroup heap_mb log cpu_pct io_kb throttled_delta
# Exit: 0 = hard stall (safe to stop), 1 = slow but still working.
node_build_diagnose(){
    local cg="$1" heap_mb="$2" log="$3" cpu_pct="$4" io_kb="$5" thr="$6"
    local oom swap_mb pid state comm rss_mb max_rss=0 dstate=0 peers="" last
    oom=$(node_cg_stat "$cg/memory.events" oom_kill)
    swap_mb=$(( $(cat "$cg/memory.swap.current" 2>/dev/null || echo 0) / 1048576 ))
    for pid in $(cat "$cg/cgroup.procs" 2>/dev/null); do
        state=$(awk '{print $3}' "/proc/$pid/stat" 2>/dev/null)
        [ "$state" = "D" ] && dstate=$((dstate + 1))
        comm=$(cat "/proc/$pid/comm" 2>/dev/null)
        rss_mb=$(( $(awk '/^VmRSS:/ {print $2}' "/proc/$pid/status" 2>/dev/null || echo 0) / 1024 ))
        case "$comm" in node*|next*) [ "$rss_mb" -le "$max_rss" ] || max_rss=$rss_mb ;; esac
    done
    if command -v ss >/dev/null 2>&1; then
        peers=$(ss -tnpH 2>/dev/null | awk -v pids="$(tr '\n' ' ' < "$cg/cgroup.procs" 2>/dev/null)" '
            BEGIN {n = split(pids, p, " "); for (i = 1; i <= n; i++) want["pid=" p[i] ","] = 1}
            {for (k in want) if (index($0, k)) {print $1, $5; break}}' | sort -u | head -5 | tr '\n' ';')
    fi
    last=$(tail -n 1 "$log" 2>/dev/null | cut -c1-160)
    echo "Evidence: CPU ${cpu_pct}% of one core, disk I/O ${io_kb} KB, throttled periods +${thr}, swap ${swap_mb} MB, node RSS ${max_rss} MB (heap limit ${heap_mb} MB), processes in disk wait: ${dstate}."
    [ -z "$last" ] || echo "Last build output: $last"
    if [ "$oom" -gt 0 ]; then
        echo "Cause: the build exceeded its memory cap and the kernel killed a process (OOM)."
        echo "Fix: raise the cap by freeing RAM, or enable experimental.webpackMemoryOptimizations in next.config, or build externally."
        return 0
    fi
    if [ "$heap_mb" -gt 0 ] && [ "$max_rss" -ge $((heap_mb * 90 / 100)) ] && [ "$cpu_pct" -ge 50 ]; then
        echo "Cause: the Node.js heap is nearly full (${max_rss} of ${heap_mb} MB) and the CPU is busy; V8 is spending its time in garbage collection and making no progress."
        echo "Fix: set SHIELDPRESS_BUILD_HEAP_MB higher (for example $((heap_mb * 2))) and retry, enable experimental.webpackMemoryOptimizations in next.config, or reduce the pages/dependencies compiled at once."
        return 0
    fi
    if [ "$swap_mb" -ge 256 ] && [ "$io_kb" -ge 1024 ]; then
        echo "Cause: memory pressure; the build is swapping heavily."
        echo "Fix: free RAM, lower the heap, or build on another machine."
        return 0
    fi
    if [ "$dstate" -gt 0 ]; then
        echo "Cause: processes are blocked waiting for the disk (uninterruptible I/O); the disk or filesystem may be failing or saturated."
        echo "Fix: check 'dmesg | tail', disk space ('df -h', 'df -i') and I/O load ('iostat -x 1')."
        return 0
    fi
    if [ "$cpu_pct" -lt 5 ]; then
        if [ -n "$peers" ]; then
            echo "Cause: the build is idle, waiting on network connections: ${peers}"
            echo "Fix: the app fetches data or fonts at build time (for example page generation calling an API). Check that those hosts are reachable from this server, or make the pages not depend on them during build."
        else
            echo "Cause: the build is idle with no CPU, disk or network activity; a child process is waiting or deadlocked."
            echo "Fix: retry the build; if it repeats, inspect the app's build script and the last output above."
        fi
        return 0
    fi
    if [ "$thr" -gt 0 ]; then
        echo "Cause: the build is CPU-bound and throttled by its CPU quota. It is slow, not hung."
        return 1
    fi
    echo "Cause: the build is computing (CPU ${cpu_pct}%) without output. It is slow, not hung."
    return 1
}

# Watch a build's cgroup; warn on stalls and stop hard stalls.
# Args: unit heap_mb log warn_minutes stop_minutes [silent_stop_minutes]
node_build_watchdog(){
    local unit="$1" heap_mb="$2" log="$3" warn_min="$4" stop_min="$5" silent_min="${6:-20}"
    local interval="${SHIELDPRESS_BUILD_WATCH_INTERVAL:-30}" minute="${SHIELDPRESS_BUILD_WATCH_MINUTE_SECONDS:-60}"
    local cg="/sys/fs/cgroup/system.slice/$unit.service"
    [ -n "${SHIELDPRESS_BUILD_CGROUP:-}" ] && cg="$SHIELDPRESS_BUILD_CGROUP"
    local quiet=0 warned=0 prev cur size prev_size=0
    local cpu0 io0 thr0 cpu1 io1 thr1 cpu_pct io_kb thr diag
    until [ -d "$cg" ]; do sleep 1; done
    prev=$(node_build_snapshot "$cg")
    while sleep "$interval"; do
        [ -d "$cg" ] || return 0
        cur=$(node_build_snapshot "$cg")
        read -r cpu0 io0 thr0 _ _ <<< "$prev"
        read -r cpu1 io1 thr1 _ _ <<< "$cur"
        size=$(stat -c %s "$log" 2>/dev/null || echo 0)
        cpu_pct=$(( (cpu1 - cpu0) / (interval * 10000) ))
        io_kb=$(( (io1 - io0) / 1024 ))
        thr=$((thr1 - thr0))
        if [ "$size" -gt "$prev_size" ] || [ "$io_kb" -ge 256 ]; then
            [ "$warned" -eq 0 ] || echo "[BUILD] Build is making progress again."
            quiet=0; warned=0
        else
            quiet=$((quiet + interval))
        fi
        prev="$cur"; prev_size="$size"
        if [ "$quiet" -ge $((warn_min * minute)) ] && [ "$warned" -eq 0 ]; then
            warned=1
            echo; echo "[BUILD] No output or disk activity for $((quiet / minute)) min. Diagnosing:"
            node_build_diagnose "$cg" "$heap_mb" "$log" "$cpu_pct" "$io_kb" "$thr" | sed 's/^/[BUILD] /'
        fi
        if [ "$stop_min" -gt 0 ] && [ "$quiet" -ge $((stop_min * minute)) ]; then
            diag=$(node_build_diagnose "$cg" "$heap_mb" "$log" "$cpu_pct" "$io_kb" "$thr")
            if [ $? -eq 0 ]; then
                { echo "Build stopped automatically after $((quiet / minute)) min without progress."; echo "$diag"; } > "$log.diag"
                echo; echo "[BUILD] Stopping the stalled build."
                systemctl stop "$unit" >/dev/null 2>&1
                return 0
            fi
        fi
        # A build that stays busy but silent for a very long time is almost
        # certainly stuck (for example a bundler loop), not merely slow.
        if [ "$stop_min" -gt 0 ] && [ "$silent_min" -gt 0 ] && [ "$quiet" -ge $((silent_min * minute)) ]; then
            diag=$(node_build_diagnose "$cg" "$heap_mb" "$log" "$cpu_pct" "$io_kb" "$thr")
            {
                echo "Build stopped automatically: no output or disk activity for $((quiet / minute)) min while the CPU stayed busy."
                echo "$diag"
                echo "Cause: the build is most likely stuck in the bundler (a normal build prints progress or writes files within minutes)."
                echo "Fix: retry with the other bundler, for example SHIELDPRESS_NEXT_BUNDLER=turbopack (or webpack), and check that the Next.js version and Node.js version match your development machine."
            } > "$log.diag"
            echo; echo "[BUILD] Stopping the stuck build."
            systemctl stop "$unit" >/dev/null 2>&1
            return 0
        fi
    done
}

# Explain a finished, failed build from its output.
node_build_postmortem(){
    local log="$1" heap_mb="$2" errors
    echo
    if [ -s "$log.diag" ]; then
        sed 's/^/[BUILD] /' "$log.diag"
        return 0
    fi
    if grep -qiE 'heap out of memory|Reached heap limit' "$log" 2>/dev/null; then
        echo "[BUILD] Cause: the Node.js heap limit (${heap_mb} MB) was reached."
        echo "[BUILD] Fix: set SHIELDPRESS_BUILD_HEAP_MB higher (for example $((heap_mb * 2))) and retry, or enable experimental.webpackMemoryOptimizations in next.config."
    elif grep -qiE 'result: oom-kill|oom-kill' "$log" 2>/dev/null; then
        echo "[BUILD] Cause: the build exceeded its memory cap and was killed by the kernel."
        echo "[BUILD] Fix: free RAM, enable experimental.webpackMemoryOptimizations, or build externally."
    elif grep -qiE 'result: timeout' "$log" 2>/dev/null; then
        echo "[BUILD] Cause: the build exceeded its time limit. Set SHIELDPRESS_BUILD_TIMEOUT (for example 90m) if the build is legitimately slow."
    elif grep -qiE 'pnpm: (command not found|not found)|pnpm: No such file' "$log" 2>/dev/null; then
        echo "[BUILD] Cause: pnpm is missing from the build environment."
        echo "[BUILD] Fix: pin packageManager to pnpm@x.y.z and retry deployment so ShieldPress prepares that version."
    elif grep -qiE "font/google|fonts\.googleapis|fonts\.gstatic|Failed to fetch .*font" "$log" 2>/dev/null; then
        echo "[BUILD] Cause: next/font/google could not load Google Fonts during the build."
        echo "[BUILD] Fix: check the server can reach fonts.googleapis.com and fonts.gstatic.com (for example: curl -sI https://fonts.googleapis.com), then retry; or switch the app to next/font/local so builds do not need the network."
    else
        errors=$(grep -iE "Module not found|Failed to compile|Type error|SyntaxError|Cannot find module|ERR!|error TS|Error:" "$log" 2>/dev/null | awk '!seen[$0]++' | head -n 5 | cut -c1-200)
        if [ -n "$errors" ]; then
            echo "[BUILD] Cause: the application code or dependencies failed to build:"
            echo "$errors" | sed 's/^/[BUILD]   /'
            echo "[BUILD] Fix: correct the error above in the app, then deploy again."
        else
            echo "[BUILD] The build failed; the cause is not recognised. Review the full output above."
        fi
    fi
}

# A previous build may leave its fixed-name unit behind (closed menu, crash).
# Refuse to overlap a live build; clear a finished or failed leftover.
# Exit: 0 = unit name is free, 1 = a build is still running.
node_build_unit_prepare(){
    local unit="$1" active started
    systemctl cat "$unit.service" >/dev/null 2>&1 || return 0
    active=$(systemctl is-active "$unit.service" 2>/dev/null)
    case "$active" in
        active|activating|deactivating)
            started=$(systemctl show "$unit.service" -p ActiveEnterTimestamp --value 2>/dev/null)
            echo "A previous Node.js build is still running (started: ${started:-unknown})."
            echo "Wait for it to finish, or stop it with: systemctl stop $unit"
            return 1 ;;
    esac
    systemctl reset-failed "$unit.service" >/dev/null 2>&1 || true
    echo "Cleared a finished build unit left over from an earlier run."
    return 0
}

# Choose the Next.js bundler. Turbopack is the Next 16 default and is far
# lighter on large hosts; webpack stays the default on small hosts, where
# Turbopack can stall. SHIELDPRESS_NEXT_BUNDLER=webpack|turbopack|auto overrides.
# Prints the flag to append, or nothing when the build script already names one.
node_next_bundler(){
    local package_json="$1" total_mb="$2" choice="${SHIELDPRESS_NEXT_BUNDLER:-auto}"
    grep -Eq '"next"[[:space:]]*:' "$package_json" || return 0
    grep -Eq '"build"[[:space:]]*:[^,}]*next[[:space:]]+build' "$package_json" || return 0
    grep -Eq '"build"[[:space:]]*:[^,}]*--(webpack|turbopack)' "$package_json" && return 0
    case "$choice" in
        webpack|turbopack) echo "--$choice" ;;
        *) if [ "$total_mb" -ge 8192 ]; then echo "--turbopack"; else echo "--webpack"; fi ;;
    esac
}

# Next rewrites tsconfig.json to list its dist directory. Because every build
# uses a temporary dist directory, that would accumulate entries. Restore the
# original file when the only change is lines naming this build's dist dir.
node_restore_tsconfig(){
    local tsconfig="$1" backup="$2" dist_dir="$3"
    [ -f "$backup" ] && [ -f "$tsconfig" ] && [ -n "$dist_dir" ] || return 0
    cmp -s "$backup" "$tsconfig" && return 0
    local norm='s/[[:space:]]*,[[:space:]]*$//; s/[[:space:]]*$//'
    if diff <(sed "$norm" "$backup") <(grep -vF -- "$dist_dir/" "$tsconfig" | sed "$norm") >/dev/null 2>&1; then
        cat "$backup" > "$tsconfig"
    fi
}

run_node_build(){
    local user="$1"
    local app_root="$2"
    local timeout_value
    local -a build_cmd=(npm run build)
    local dist_dir="${3:-}"

    local home="/home/domains/$user"
    local npm_cache="$home/.npm"
    local -a build_env=(
        "PATH=$home/.shieldpress-tools/bin:$PATH"
        "HOME=$home"
        "USER=$user"
        "LOGNAME=$user"
        "NPM_CONFIG_CACHE=$npm_cache"
        "RAYON_NUM_THREADS=1"
        "UV_THREADPOOL_SIZE=1"
        "MALLOC_ARENA_MAX=2"
    )
    if [ "${NODE_PACKAGE_MANAGER:-npm}" = pnpm ]; then
        if [ -x "$home/.shieldpress-tools/bin/pnpm" ]; then
            build_cmd=("$home/.shieldpress-tools/bin/pnpm" run build)
        else
            local pnpm_bin
            pnpm_bin=$(command -v pnpm) || { fail 'pnpm is missing from the build environment.'; return 1; }
            build_cmd=("$pnpm_bin" run build)
        fi
    fi
    [ -n "$dist_dir" ] && build_env+=("NEXT_DIST_DIR=$dist_dir")

    # A V8 heap limit alone does not bound native allocations or child workers.
    # Keep all build children in one cgroup and reserve 40% of physical RAM
    # for the live app, database and SSH. Refuse an unbounded fallback.
    if ! command -v systemd-run >/dev/null 2>&1 || \
       ! grep -qw memory /sys/fs/cgroup/cgroup.controllers 2>/dev/null; then
        fail "Bounded builds require systemd and the cgroup v2 memory controller."
        return 1
    fi
    local total_mb swap_free_mb memory_mb swap_mb heap_mb build_cpus profile_timeout profile
    total_mb=$(awk '/^MemTotal:/ {print int($2 / 1024)}' /proc/meminfo)
    swap_free_mb=$(awk '/^SwapFree:/ {print int($2 / 1024)}' /proc/meminfo)
    profile=$(node_build_profile "$total_mb" "$swap_free_mb" "$(nproc)") || {
        fail "Insufficient RAM or invalid resource metrics for a bounded production build."
        return 1
    }
    read -r memory_mb swap_mb heap_mb build_cpus profile_timeout <<< "$profile"
    timeout_value="${SHIELDPRESS_BUILD_TIMEOUT:-$profile_timeout}"
    local bundler_flag
    bundler_flag=$(node_next_bundler "$app_root/package.json" "$total_mb")
    if [ -n "$bundler_flag" ]; then
        if [ "${NODE_PACKAGE_MANAGER:-npm}" = pnpm ]; then
            build_cmd+=("$bundler_flag")
        else
            build_cmd+=(-- "$bundler_flag")
        fi
        echo "Next.js bundler: ${bundler_flag#--} (set SHIELDPRESS_NEXT_BUNDLER=webpack|turbopack to override)."
    fi
    local stall_silent="${SHIELDPRESS_BUILD_SILENT_STOP_MINUTES:-20}"
    if ! [[ "$stall_silent" =~ ^[0-9]+$ ]]; then
        fail "SHIELDPRESS_BUILD_SILENT_STOP_MINUTES must be a number of minutes (0 disables)."
        return 1
    fi
    if [ -n "${SHIELDPRESS_BUILD_HEAP_MB:-}" ]; then
        if ! [[ "$SHIELDPRESS_BUILD_HEAP_MB" =~ ^[1-9][0-9]*$ ]] || [ "$SHIELDPRESS_BUILD_HEAP_MB" -gt $((memory_mb * 80 / 100)) ]; then
            fail "SHIELDPRESS_BUILD_HEAP_MB must be a positive number of MB no larger than 80% of the build memory cap (${memory_mb}M)."
            return 1
        fi
        heap_mb="$SHIELDPRESS_BUILD_HEAP_MB"
    fi
    local stall_warn="${SHIELDPRESS_BUILD_STALL_WARN_MINUTES:-5}" stall_stop="${SHIELDPRESS_BUILD_STALL_STOP_MINUTES:-15}"
    if ! [[ "$stall_warn" =~ ^[1-9][0-9]*$ && "$stall_stop" =~ ^[0-9]+$ ]]; then
        fail "SHIELDPRESS_BUILD_STALL_WARN_MINUTES must be positive and SHIELDPRESS_BUILD_STALL_STOP_MINUTES a number (0 disables auto-stop)."
        return 1
    fi
    if ! [[ "$timeout_value" =~ ^[1-9][0-9]*[smh]$ ]]; then
        fail "SHIELDPRESS_BUILD_TIMEOUT must be a positive duration such as 60m."
        return 1
    fi
    if grep -Eq '"next"[[:space:]]*:' "$app_root/package.json"; then
        if [ $((memory_mb + swap_mb)) -lt 1536 ]; then
            fail "Next.js build budget is below 1536M. Provision swap or build on another machine and deploy the artifact."
            return 1
        fi
        local next_config
        for next_config in "$app_root"/next.config.{js,mjs,ts,cjs}; do
            [ -f "$next_config" ] || continue
            if ! grep -Eq 'webpackMemoryOptimizations[[:space:]]*:[[:space:]]*true' "$next_config"; then
                warn "For low-memory Next.js builds, enable experimental.webpackMemoryOptimizations and webpackBuildWorker in next.config (see ShieldPress GUIDE)."
            fi
            break
        done
    fi
    # Compilation can sustain a working set near MemoryMax. A lower
    # MemoryHigh repeatedly reclaims that working set and can turn a build
    # into a timeout. Enforce the hard cap without early reclaim throttling.
    build_env+=("NODE_OPTIONS=--max-old-space-size=$heap_mb")

    # A fixed unit name also prevents overlapping builds after a disconnected
    # menu loses its deploy lock. RuntimeMaxSec and KillMode bound all children
    # even when SSH disappears; --wait preserves the build's exit status.
    local -a service_env=()
    local item
    for item in "${build_env[@]}"; do service_env+=("--setenv=$item"); done
    local build_lock="$home/.shieldpress-build.lock"
    touch "$build_lock" && chown "$user:$user" "$build_lock" || return 1
    echo "Build limits: ${memory_mb}M RAM, ${swap_mb}M swap, ${heap_mb}M V8 heap, $build_cpus CPU(s)"
    echo "Hard RAM limit enforced without early memory throttling; timeout: $timeout_value."
    # Pipe output through cat: passing a regular log file directly to systemd
    # via --pipe can fail under SELinux. Preserve systemd-run's exit status.
    local -a build_status
    if ! node_build_unit_prepare shieldpress-node-build; then
        fail "Another build is already running; not starting a second one."
        return 1
    fi
    local build_log watchdog=""
    build_log=$(mktemp "${TMPDIR:-/tmp}/shieldpress-build.XXXXXX") || return 1
    local ts_backup=""
    if [ -f "$app_root/tsconfig.json" ]; then
        ts_backup=$(mktemp "${TMPDIR:-/tmp}/shieldpress-tsconfig.XXXXXX") && cat "$app_root/tsconfig.json" > "$ts_backup" || ts_backup=""
    fi
    node_build_watchdog shieldpress-node-build "$heap_mb" "$build_log" "$stall_warn" "$stall_stop" "$stall_silent" &
    watchdog=$!
    systemd-run --unit=shieldpress-node-build --collect --wait --pipe \
        --property="User=$user" --property="WorkingDirectory=$app_root" \
        --property=MemoryHigh=infinity \
        --property="MemoryMax=${memory_mb}M" --property="MemorySwapMax=${swap_mb}M" \
        --property="CPUQuota=$((build_cpus * 100))%" --property="RuntimeMaxSec=$timeout_value" \
        --property=TimeoutStopSec=30s --property=KillMode=control-group \
        "${service_env[@]}" /usr/bin/flock -n "$build_lock" "${build_cmd[@]}" </dev/null 2>&1 | tee -a "$build_log"
    build_status=("${PIPESTATUS[@]}")
    kill "$watchdog" 2>/dev/null; wait "$watchdog" 2>/dev/null
    if [ -n "$ts_backup" ]; then
        node_restore_tsconfig "$app_root/tsconfig.json" "$ts_backup" "$dist_dir"
        rm -f -- "$ts_backup"
    fi
    if [ "${build_status[0]}" -ne 0 ]; then
        warn "Build failed (exit ${build_status[0]})."
        node_build_postmortem "$build_log" "$heap_mb"
        warn "Do not stop the database to free RAM; build externally if the server cannot hold the build."
        local saved_log="${LOG_DIR:-/var/shieldpress/logs}/node-build-last.log"
        mkdir -p "$(dirname "$saved_log")" 2>/dev/null
        if install -m 600 "$build_log" "$saved_log" 2>/dev/null; then
            warn "Full build output saved to $saved_log"
        fi
        rm -f -- "$build_log" "$build_log.diag"
        return "${build_status[0]}"
    fi
    rm -f -- "$build_log" "$build_log.diag"
    return "${build_status[1]}"
}

cleanup_stale_next_lock(){
    local app_root="$1"
    [ -f "$app_root/.next/lock" ] || return 0

    # Never remove a lock belonging to a live Next build.
    if ! pgrep -af "$app_root/.next/build" >/dev/null 2>&1; then
        rm -f "$app_root/.next/lock"
        warn "Removed stale Next.js build lock"
    fi
}

prepare_node_dependency_install(){
    local user="$1"
    local domain_path="$2"
    local home="/home/domains/$user"
    local app_root="$domain_path/public_html"
    local npm_cache="$home/.npm"

    # npm writes cache/log files below HOME. Repair this separately from the
    # application tree because fix_node_app_permissions cannot reach it.
    mkdir -p "$npm_cache"
    chown -R "$user:$user" "$npm_cache"
    chmod 700 "$npm_cache"

    # A copied or interrupted node_modules tree can contain missing entries
    # and make npm emit TAR_ENTRY_ERROR/ENOTEMPTY during reconciliation. It is
    # generated state, so rebuild it from the lockfile/package manifest.
    if [ -d "$app_root/node_modules" ] || [ -L "$app_root/node_modules" ]; then
        rm -rf "${app_root:?}/node_modules"
    fi

    # Verify is best-effort: npm can still download a clean cache entry when
    # the cache contains an old/incomplete package.
    run_pm2 "$user" npm cache verify >/dev/null 2>&1 || true
}

fix_node_app_permissions(){
    local user="$1"
    local domain_path="$2"
    local app_root="$domain_path/public_html"

    # Ownership and mode repair skip generated trees; Next.js creates these as
    # the app user and npm install repairs node_modules separately below.
    local -a mode_prune=( -path "$app_root/node_modules" -o -path "$app_root/vendor" )
    mode_prune+=( -o -path "$app_root/.next" -o -path "$app_root/.next.*" -o -path "$app_root/.next-release" -o -path "$app_root/.next-release.*" )
    find "$app_root" \( "${mode_prune[@]}" \) -prune -o -exec chown "$user:$user" {} +
    # Batch chmod calls so source trees do not spawn one process per entry.
    find "$app_root" \( "${mode_prune[@]}" \) -prune -o -type d -exec chmod 755 {} +
    find "$app_root" \( "${mode_prune[@]}" \) -prune -o -type f -exec chmod 644 {} +
    [ -f "$app_root/.env" ] && chmod 600 "$app_root/.env"
    [ -f "$app_root/package.json" ] && chmod 644 "$app_root/package.json"
    [ -f "$app_root/package-lock.json" ] && chmod 644 "$app_root/package-lock.json"

    if [ -d "$app_root/node_modules" ]; then
        chown -R "$user:$user" "$app_root/node_modules"
        find "$app_root/node_modules" -type d -exec chmod 755 {} +
        [ -d "$app_root/node_modules/.bin" ] && find -L "$app_root/node_modules/.bin" -type f -exec chmod 755 {} +
    fi

    return 0
}

repair_selected_node_permissions(){
    local sysuser
    sysuser=$(grep "^SYSTEM_USER=" "$ENV_FILE" | cut -d= -f2 | tr -d '[:space:]')
    sysuser="${sysuser:-$CLEAN_DOMAIN}"
    run_with_progress "Repair Node.js permissions" "$DOMAIN_PATH/tmp/.node-permissions-time" fix_node_app_permissions "$sysuser" "$DOMAIN_PATH"
    ok "Permissions fixed before PM2 start/restart (owner: $sysuser)"
}

# Make this user's PM2 daemon (and whatever it has saved via `pm2 save`) come
# back after a reboot.  The stock `pm2 startup` unit is Type=forking and uses
# a PID file below /home/domains.  SELinux/systemd can reject that PID file,
# leaving an otherwise healthy app unmanaged after reboot.  Replace just the
# service start command with PM2's foreground mode so systemd supervises it
# directly instead of trusting that PID file.
pm2_persist_startup(){
    local user="$1"
    local home="/home/domains/$user"
    local out="/tmp/.pm2-startup-${user}.$$"
    local startup_cmd
    local pm2_bin
    local service="pm2-${user}.service"
    local dropin="/etc/systemd/system/${service}.d/shieldpress-foreground.conf"

    pm2_bin=$(command -v pm2 2>/dev/null) || {
        fail "PM2 executable not found; cannot configure startup"
        return 1
    }

    env HOME="$home" PM2_HOME="$home/.pm2" "$pm2_bin" startup systemd -u "$user" --hp "$home" >"$out" 2>&1 || {
        rm -f "$out"
        fail "Could not create systemd startup for $user"
        return 1
    }
    startup_cmd=$(grep -E '^(sudo )?env PATH=.*pm2 .*systemd' "$out" | tail -1)
    if [ -n "$startup_cmd" ] && ! bash -c "$startup_cmd" >/dev/null 2>&1; then
        rm -f "$out"
        fail "Could not enable systemd startup for $user"
        return 1
    fi
    rm -f "$out"

    [ -f "/etc/systemd/system/$service" ] || {
        fail "Systemd unit was not created for $user"
        return 1
    }
    mkdir -p "$(dirname "$dropin")" || return 1
    cat > "$dropin" <<EOF
[Service]
Type=simple
PIDFile=
ExecStart=
ExecStart=$pm2_bin resurrect --no-daemon
EOF
    systemctl daemon-reload || return 1
    systemctl enable "$service" >/dev/null || {
        fail "Could not enable systemd startup for $user"
        return 1
    }
    run_pm2 "$user" pm2 save >/dev/null 2>&1 || true

    # Hand the existing daemon to systemd now. This gives the same process
    # model on first deploy and after reboot, and surfaces startup errors
    # immediately instead of waiting for the next reboot.
    run_pm2 "$user" pm2 kill >/dev/null 2>&1 || true
    systemctl reset-failed "$service" 2>/dev/null || true
    if ! systemctl restart "$service" || ! systemctl is-active --quiet "$service"; then
        fail "Systemd PM2 startup failed for $user"
        return 1
    fi
}

backup_node_app(){
    select_node_domain || return
    backup_selected_node_app
}

backup_selected_node_app(){
    local backup_root="$BACKUP_GLOBAL_DIR/nodejs/$CLEAN_DOMAIN"
    local ts
    local backup_file
    ts=$(date +%Y%m%d-%H%M%S)
    backup_file="$backup_root/${CLEAN_DOMAIN}-${ts}.tar.gz"

    mkdir -p "$backup_root"

    # Deploy backups contain source only. Runtime/config files and large or
    # user-generated directories must never be copied into this archive.
    tar -czf "$backup_file" \
        --exclude="./node_modules" \
        --exclude="*/node_modules" \
        --exclude="./uploads" \
        --exclude="*/uploads" \
        --exclude="./public" \
        --exclude="*/public" \
        -C "$DOMAIN_PATH/public_html" . 2>/dev/null || {
        fail "Backup failed"
        return 1
    }

    LAST_NODE_BACKUP_FILE="$backup_file"
    ok "Backup created: $backup_file"
}

select_node_deploy_mode(){
    echo ""
    echo "Deploy mode:"
    echo "  1) Standard update — build + PM2 restart/update environment"
    echo "  2) Initial deploy — install dependencies, Prisma migrations, build, start"
    echo "  3) Dependencies + DB migration — install, Prisma migrations, build, restart"
    echo ""
    echo "  0) Back"
    read -p "Select mode [1]: " NODE_DEPLOY_MODE
    case "${NODE_DEPLOY_MODE}" in 0) return 1 ;; esac
    NODE_DEPLOY_MODE="${NODE_DEPLOY_MODE:-1}"
    case "$NODE_DEPLOY_MODE" in
        1|2|3) return 0 ;;
        *) fail "Invalid deploy mode"; return 1 ;;
    esac
}

confirm_node_backup(){
    local answer
    read -p "Backup source before deploy? [Y/n]: " answer
    answer="${answer:-Y}"
    [[ "$answer" =~ ^[Yy]$ ]] && return 0
    [[ "$answer" =~ ^[Nn]$ ]] && return 1
    warn "Invalid answer; backup will be created"
    return 0
}

is_prisma_project(){
    [ -f "prisma/schema.prisma" ] || grep -q '"prisma"' package.json 2>/dev/null
}

confirm_prisma_migration(){
    echo ""
    warn "Prisma migrations can change production database data/schema."
    echo "Confirm that a current database backup exists and the committed migration SQL was reviewed."
    read -p "Apply pending Prisma migrations now? [y/N]: " PRISMA_CONFIRM
    [[ "$PRISMA_CONFIRM" =~ ^[Yy]$ ]] || { warn "Database migration cancelled; deployment was not started."; return 1; }
}

run_prisma_migrations(){
    local user="$1"
    is_prisma_project || return 0

    # Production must only apply reviewed migrations committed from local
    # development. `db push` deliberately has no migration history and is not
    # used here.
    if [ ! -d "prisma/migrations" ] || ! find "prisma/migrations" -mindepth 2 -name migration.sql -print -quit | grep -q .; then
        fail "Prisma project has no committed prisma/migrations files. Create them locally with: npx prisma migrate dev --name <change>"
        return 1
    fi

    confirm_prisma_migration || return 1
    echo "Step $step: Applying reviewed Prisma migrations..."
    run_pm2 "$user" npx prisma migrate deploy || {
        fail "Prisma migrate deploy failed; PM2 was not restarted."
        return 1
    }
    run_pm2 "$user" npx prisma generate || {
        fail "Prisma generate failed; PM2 was not restarted."
        return 1
    }
    ok "Prisma migrations applied and client generated"
    ((step++))
}

install_node_runtime(){
    install_shieldpress_nodejs
}

select_node_domain(){
    DOMAIN_CHOICES=()
    local i=1

    echo ""
    echo "Node.js Domains:"
    echo "--------------------------------"
    for env in "$DOMAINS_ROOT"/*/config/domain.env; do
        [ -f "$env" ] || continue
        APP_TYPE=$(grep "^APP_TYPE=" "$env" | cut -d= -f2 | tr -d '[:space:]')
        [ "$APP_TYPE" = "nodejs" ] || continue
        DOMAIN=$(grep "^DOMAIN=" "$env" | cut -d= -f2)
        NODE_APP_PORT=$(grep "^NODE_APP_PORT=" "$env" | cut -d= -f2 | tr -d '[:space:]')
        echo "  $i) $DOMAIN (port ${NODE_APP_PORT:-N/A})"
        DOMAIN_CHOICES[$i]=$(dirname "$(dirname "$env")")
        ((i++))
    done

    [ $i -eq 1 ] && { warn "No Node.js domains found"; return 1; }

    echo "  0) Back"
    read -p "Select: " choice
    case "${choice}" in 0|"") return 1 ;; esac
    DOMAIN_PATH="${DOMAIN_CHOICES[$choice]}"
    [ -n "$DOMAIN_PATH" ] || { fail "Invalid selection"; return 1; }

    ENV_FILE="$DOMAIN_PATH/config/domain.env"
    DOMAIN=$(grep "^DOMAIN=" "$ENV_FILE" | cut -d= -f2)
    CLEAN_DOMAIN=$(basename "$DOMAIN_PATH")
    NODE_APP_PORT=$(grep "^NODE_APP_PORT=" "$ENV_FILE" | cut -d= -f2 | tr -d '[:space:]')
    # Recover the configured proxy port for older/incomplete domain.env files.
    if ! [[ "$NODE_APP_PORT" =~ ^[0-9]+$ ]]; then
        NODE_APP_PORT=$(grep -oE 'proxy_pass http://127\.0\.0\.1:[0-9]+' \
            "/etc/nginx/conf.d/${CLEAN_DOMAIN}.conf" 2>/dev/null | grep -oE '[0-9]+$' | head -1)
    fi
    NODE_APP_PORT="${NODE_APP_PORT:-3000}"
    if ! [[ "$NODE_APP_PORT" =~ ^[0-9]+$ ]] || [ "$NODE_APP_PORT" -lt 1 ] || [ "$NODE_APP_PORT" -gt 65535 ]; then
        fail "Invalid Node.js app port in $ENV_FILE"
        return 1
    fi
    NODE_ENTRY=$(grep "^NODE_ENTRY=" "$ENV_FILE" | cut -d= -f2)
    NODE_ENTRY="${NODE_ENTRY:-app.js}"
    return 0
}

create_node_domain(){
    install_node_runtime || return 1
    ADD_DOMAIN_APP=nodejs bash "$DOMAIN_MODULE/add-domain.sh"
}

list_node_domains(){
    echo ""
    echo "Node.js Domains (PM2 overview):"
    printf '  %-25s %-7s %-9s %-6s %-10s %-8s %-8s %-10s %s\n' \
        "DOMAIN" "PORT" "LISTENING" "PM2 ID" "STATUS" "RESTARTS" "PID" "MEMORY" "RUN AS / UPTIME"
    printf '  %s\n' "----------------------------------------------------------------------------------------------------------------"
    local found=0
    for env in "$DOMAINS_ROOT"/*/config/domain.env; do
        [ -f "$env" ] || continue
        APP_TYPE=$(grep "^APP_TYPE=" "$env" | cut -d= -f2)
        [ "$APP_TYPE" = "nodejs" ] || continue
        found=1
        DOMAIN=$(grep "^DOMAIN=" "$env" | cut -d= -f2)
        ROOT=$(grep "^ROOT=" "$env" | cut -d= -f2)
        NODE_APP_PORT=$(grep "^NODE_APP_PORT=" "$env" | cut -d= -f2 | tr -d '[:space:]')
        local pm2_name=$(basename "$(dirname "$(dirname "$env")")")
        local app_root="$(dirname "$(dirname "$env")")/public_html"
        local row=""
        local run_as="$pm2_name"
        if command -v pm2 >/dev/null 2>&1; then
            row=$(pm2_app_row "$pm2_name" "$pm2_name" "$app_root")
            if [ -z "$row" ]; then
                row=$(root_pm2_app_row "$pm2_name" "$app_root")
                [ -n "$row" ] && run_as="root (migrate)"
            fi
        fi
        local pm2_id="-" pm2_state="not running" restarts="-" pid="-" uptime="-" memory="-"
        [ -n "$row" ] && IFS='|' read -r pm2_id pm2_state restarts pid uptime memory <<< "$row"
        local listening="no"
        port_is_listening "$NODE_APP_PORT" && listening="yes"
        printf '  %-25s %-7s %-9s %-6s %-10s %-8s %-8s %-10s %s / %s\n' \
            "$DOMAIN" "$NODE_APP_PORT" "$listening" "$pm2_id" "$pm2_state" "$restarts" "$pid" \
            "$(format_pm2_memory "$memory")" "$run_as" "$(format_pm2_uptime "$uptime")"
    done
    [ "$found" = "0" ] && warn "No Node.js domains found"
}

list_running_node_apps(){
    echo ""
    echo "Running Node.js Apps (PM2):"
    echo "--------------------------------"
    if ! command -v pm2 >/dev/null 2>&1; then
        warn "PM2 is not installed"
        return
    fi
    # Each domain now runs its own PM2 daemon under its own Linux user (see
    # run_pm2), so there is no single global "pm2 status" anymore - show one
    # per domain.
    local found=0
    for env in "$DOMAINS_ROOT"/*/config/domain.env; do
        [ -f "$env" ] || continue
        [ "$(grep "^APP_TYPE=" "$env" | cut -d= -f2)" = "nodejs" ] || continue
        found=1
        local dom_user
        dom_user=$(basename "$(dirname "$(dirname "$env")")")
        echo "--- $dom_user ---"
        run_pm2 "$dom_user" pm2 status
        local root_row
        root_row=$(root_pm2_app_row "$dom_user" "$(dirname "$(dirname "$env")")/public_html")
        if [ -n "$root_row" ]; then
            warn "$dom_user also has a legacy root PM2 entry; migrate it before Start/Restart/Deploy."
            echo "--- $dom_user (root legacy) ---"
            pm2 status "$dom_user"
        fi
    done
    [ "$found" = "0" ] && warn "No Node.js domains found"
}

# ==========================================
# PM2 START APP
# ==========================================

start_node_app(){
    select_node_domain || return
    ensure_pm2 || return
    prepare_root_pm2_for_action || return
    migrate_legacy_domain_pm2_name || return
    assert_node_port_available || return
    cd "$DOMAIN_PATH/public_html" || return
    repair_selected_node_permissions || return

    local pm2_name="$CLEAN_DOMAIN"

    # Stop old systemd service if exists (migration)
    local old_service="${CLEAN_DOMAIN}-node.service"
    if systemctl is-active --quiet "$old_service" 2>/dev/null; then
        warn "Stopping old systemd service (migrating to PM2)..."
        systemctl stop "$old_service" 2>/dev/null
        systemctl disable "$old_service" 2>/dev/null
    fi

    echo ""
    echo "Start mode:"
    echo "  1) npm start (recommended for Next.js, etc.)"
    echo "  2) node $NODE_ENTRY"
    echo "  3) Next.js standalone (node .next-release/standalone/server.js or .next/standalone/server.js)"
    echo ""
    echo "  0) Back"
    read -p "Select mode [1]: " PM2_MODE
    case "${PM2_MODE}" in 0) return 0 ;; esac
    PM2_MODE="${PM2_MODE:-1}"

    # Keep an existing process. Repeated starts should restart the same PM2
    # app instead of deleting it and creating a second daemon entry.
    if run_pm2 "$pm2_name" pm2 describe "$pm2_name" >/dev/null 2>&1; then
        restart_pm2_app_with_config "$pm2_name" || {
            fail "PM2 restart failed"
            return 1
        }
        pm2_persist_startup "$pm2_name"
        ok "App restarted via PM2: $pm2_name (PORT=$NODE_APP_PORT)"
    else
    case "$PM2_MODE" in
        1)
            if is_nextjs_app; then
                start_pm2_next_app "$pm2_name" || {
                    fail "Next.js PM2 start failed on port $NODE_APP_PORT"
                    return 1
                }
            else
                run_pm2 "$pm2_name" PORT=${NODE_APP_PORT} NODE_ENV=production pm2 start npm --name "$pm2_name" --update-env -- start || {
                    fail "PM2 start failed"
                    return 1
                }
            fi
            ;;
        2)
            if [ ! -f "$DOMAIN_PATH/public_html/$NODE_ENTRY" ]; then
                fail "Entry file not found: $NODE_ENTRY"
                return 1
            fi
            run_pm2 "$pm2_name" PORT=${NODE_APP_PORT} NODE_ENV=production pm2 start "$NODE_ENTRY" --name "$pm2_name" --update-env || {
                fail "PM2 start failed"
                return 1
            }
            ;;
        3)
            local standalone_server=".next/standalone/server.js"
            [ -f ".next-release/standalone/server.js" ] && standalone_server=".next-release/standalone/server.js"
            if [ ! -f "$standalone_server" ]; then
                fail "Next.js standalone server not found. Run Deploy/Build first."
                return 1
            fi
            run_pm2 "$pm2_name" PORT=${NODE_APP_PORT} NODE_ENV=production pm2 start "$standalone_server" --name "$pm2_name" --update-env || {
                fail "PM2 start failed"
                return 1
            }
            ;;
        *)
            fail "Invalid mode"
            return 1
            ;;
    esac

        pm2_persist_startup "$pm2_name"
        ok "App started with PM2: $pm2_name (PORT=$NODE_APP_PORT)"
    fi
    echo ""
    run_pm2 "$pm2_name" pm2 status "$pm2_name"
}

# ==========================================
# PM2 STOP APP
# ==========================================

stop_node_app(){
    select_node_domain || return
    ensure_pm2 || return

    local pm2_name="$CLEAN_DOMAIN"
    confirm_action "Stopping will take this app offline." || return
    if run_pm2 "$pm2_name" pm2 describe "$pm2_name" >/dev/null 2>&1; then
        run_pm2 "$pm2_name" pm2 stop "$pm2_name" 2>/dev/null && \
            ok "PM2 app stopped: $pm2_name" || fail "PM2 app could not be stopped: $pm2_name"
        return
    fi
    if [ -n "$(root_pm2_app_row "$pm2_name" "$DOMAIN_PATH/public_html")" ]; then
        warn "Stopping the matching legacy root PM2 app for this domain."
        pm2 stop "$pm2_name" 2>/dev/null && pm2 save --force >/dev/null 2>&1 && \
            ok "Legacy root PM2 app stopped: $pm2_name" || fail "Legacy root PM2 app could not be stopped: $pm2_name"
    else
        fail "PM2 app not found: $pm2_name"
    fi
}

# ==========================================
# PM2 RESTART APP
# ==========================================

restart_node_app(){
    select_node_domain || return
    ensure_pm2 || return
    prepare_root_pm2_for_action || return
    migrate_legacy_domain_pm2_name || return
    assert_node_port_available || return
    cd "$DOMAIN_PATH/public_html" || return
    repair_selected_node_permissions || return

    local pm2_name="$CLEAN_DOMAIN"
    restart_pm2_app_with_config "$pm2_name" && \
        ok "PM2 app restarted with updated environment (PORT=$NODE_APP_PORT)" || \
        fail "PM2 app not found or restart failed"
}

# ==========================================
# DEPLOY / BUILD (with Prisma support)
# ==========================================

deploy_node_app(){
    # Serialize the entire deployment, including dependency installation and
    # release handoff. The subshell releases the lock on every return path.
    (
        command -v flock >/dev/null 2>&1 || { fail "flock is required for deploy"; exit 1; }
        mkdir -p /run/lock || exit 1
        exec 9>/run/lock/shieldpress-node-deploy.lock || exit 1
        flock -n 9 || { fail "Application deployment or cache cleanup is running. Retry shortly."; exit 1; }
        deploy_node_app_locked
    )
}

deploy_node_app_locked(){
    select_node_domain || return
    cd "$DOMAIN_PATH/public_html" || return

    if [ ! -f package.json ]; then
        warn "package.json not found"
        return
    fi

    node_project_preflight "$DOMAIN_PATH/public_html" || return 1
    ensure_pm2 || return

    select_node_deploy_mode || return
    confirm_action "This will deploy $DOMAIN." || return

    local sysuser
    sysuser=$(grep "^SYSTEM_USER=" "$ENV_FILE" | cut -d= -f2)
    sysuser="${sysuser:-$CLEAN_DOMAIN}"
    ensure_node_package_manager "$sysuser" || return 1

    # A root-owned legacy PM2 app is invisible to run_pm2 and keeps the
    # configured port occupied. Migrate it before touching build artifacts so
    # deployment cannot fail later with EADDRINUSE or root-owned .next files.
    prepare_root_pm2_for_action || return
    migrate_legacy_domain_pm2_name || return
    assert_node_port_available || return

    if confirm_node_backup; then
        backup_selected_node_app || return
    else
        warn "Source backup skipped"
    fi

    # Repair ownership before npm can create node_modules or build output.
    # PM2 is started only after the final ownership pass below.
    local pm2_name="$CLEAN_DOMAIN"
    chown root:root "$DOMAIN_PATH"
    chmod 755 "$DOMAIN_PATH"
    sp_secure_domain_control "$DOMAIN_PATH" || return 1
    run_with_progress "Repair Node.js permissions" "$DOMAIN_PATH/tmp/.node-permissions-time" fix_node_app_permissions "$sysuser" "$DOMAIN_PATH"
    [ -d "$DOMAIN_PATH/backup" ] && chown -R root:root "$DOMAIN_PATH/backup" && chmod 700 "$DOMAIN_PATH/backup"
    [ -d "$DOMAIN_PATH/tmp" ] && chown -R "$sysuser:$sysuser" "$DOMAIN_PATH/tmp" && chmod 755 "$DOMAIN_PATH/tmp"
    ok "Permissions fixed before build/start (owner: $sysuser)"

    echo ""
    local step=1

    if [ "$NODE_DEPLOY_MODE" = "2" ] || [ "$NODE_DEPLOY_MODE" = "3" ]; then
        echo "Step $step: Installing dependencies..."
        run_with_progress "Prepare dependencies" "$DOMAIN_PATH/tmp/.node-prepare-time" prepare_node_dependency_install "$sysuser" "$DOMAIN_PATH" || return 1
        install_node_project_dependencies "$sysuser" || { fail "$NODE_PACKAGE_MANAGER dependency installation failed"; return 1; }
        ok "Dependencies installed"
        audit_node_dependencies "$sysuser"
        ((step++))

        run_prisma_migrations "$sysuser" || return 1
    fi

    # Build only when package.json has an actual scripts.build entry. Parsing
    # JSON avoids false positives from npm's help output or unrelated script
    # names containing the word "build".
    local has_build_script
    has_build_script=$(node -e '
        const p = require("./package.json");
        process.stdout.write(p.scripts && typeof p.scripts.build === "string" ? "yes" : "no");
    ' 2>/dev/null || echo no)
    if [ "$has_build_script" = "yes" ]; then
        echo ""
        echo "Step $step: Building for production..."

        local previous_next=""
        local build_output=".next"
        local candidate_next=""
        local dist_dir_supported="no"

        if is_nextjs_app; then
            # Tailwind v4 scans source files automatically and respects
            # .gitignore. Unignored candidate/rollback JS can make the next
            # build scan its own generated output and exhaust memory.
            if ! grep -qxF '/.next*/' .gitignore 2>/dev/null; then
                printf '\n# ShieldPress Next.js candidate and rollback output\n/.next*/\n' >> .gitignore || return 1
                chown "$sysuser:$sysuser" .gitignore || return 1
            fi
        fi

        if is_nextjs_app && next_app_supports_dist_dir; then
            dist_dir_supported="yes"
            candidate_next=".next.candidate.$$"
            build_output="$candidate_next"
            rm -rf "$candidate_next"
            mkdir -p "$candidate_next/server/app" || {
                fail "Could not prepare candidate output for $sysuser"
                return 1
            }
            chown -R "$sysuser:$sysuser" "$candidate_next" || {
                fail "Could not assign candidate output to $sysuser"
                return 1
            }
            echo "Building separately in $candidate_next; the live build remains untouched."
        else
            cleanup_stale_next_lock "$DOMAIN_PATH/public_html"
            # Legacy path for apps whose Next config does not expose NEXT_DIST_DIR.
            if [ -d ".next" ]; then
                previous_next=".next.deploy-backup.$$"
                echo "Saving previous .next build..."
                mv .next "$previous_next" || { fail "Could not save previous .next build"; return 1; }
            fi
            mkdir -p .next/server/app || {
                fail "Could not prepare .next for $sysuser"
                return 1
            }
            chown -R "$sysuser:$sysuser" .next || {
                fail "Could not assign .next to $sysuser"
                return 1
            }
        fi

        echo "Running build as Linux user: $sysuser"
        if ! run_with_progress "Production build" "$DOMAIN_PATH/tmp/.node-build-time" run_node_build "$sysuser" "$DOMAIN_PATH/public_html" "$candidate_next"; then
            fail "Build failed"
            if [ "$dist_dir_supported" = "yes" ]; then
                rm -rf "$candidate_next"
            else
                rm -rf .next
                if [ -n "$previous_next" ] && [ -d "$previous_next" ]; then
                    mv "$previous_next" .next
                    run_with_progress "Repair Node.js permissions" "$DOMAIN_PATH/tmp/.node-permissions-time" fix_node_app_permissions "$sysuser" "$DOMAIN_PATH"
                    warn "Previous .next build restored; the running app was left untouched."
                fi
            fi
            return 1
        fi

        if [ "$dist_dir_supported" = "yes" ]; then
            if [ ! -s "$candidate_next/BUILD_ID" ]; then
                rm -rf "$candidate_next"
                fail "Candidate build has no BUILD_ID; live release was not changed."
                return 1
            fi
            # Preserve the current release until the candidate is complete.
            # The directory handoff is brief; the running PM2 process is then
            # reloaded with NEXT_DIST_DIR=.next-release.
            if [ -e .next-release ] || [ -L .next-release ]; then
                previous_next=".next-release.deploy-backup.$$"
                mv .next-release "$previous_next" || {
                    fail "Could not preserve the current .next-release"
                    return 1
                }
            fi
            mv "$candidate_next" .next-release || {
                [ -n "$previous_next" ] && mv "$previous_next" .next-release
                fail "Could not activate candidate build"
                return 1
            }
            build_output=".next-release"
        fi

        # Next.js standalone: copy public + static into the selected output.
        if [ -d "$build_output/standalone" ]; then
            echo "Detected Next.js standalone output, copying assets..."
            [ -d "public" ] && cp -r public "$build_output/standalone/"
            [ -d "$build_output/static" ] && mkdir -p "$build_output/standalone/.next" && cp -r "$build_output/static" "$build_output/standalone/.next/"
            ok "Copied public + static into standalone"
        fi

        ok "Build completed"
    fi

    # Build tools may have created new files; repair ownership before PM2.
    run_with_progress "Repair Node.js permissions" "$DOMAIN_PATH/tmp/.node-permissions-time" fix_node_app_permissions "$sysuser" "$DOMAIN_PATH"

    # Restart via PM2
    echo ""
    echo "Step $((step + 1)): Restarting app via PM2 and updating environment..."

    if run_pm2 "$pm2_name" pm2 describe "$pm2_name" >/dev/null 2>&1; then
        if restart_pm2_app_with_config "$pm2_name"; then
            ok "App reloaded via PM2 (environment updated, PORT=$NODE_APP_PORT)"
        else
                fail "PM2 restart failed"
                if [ "$dist_dir_supported" = "yes" ]; then
                    rm -rf .next-release
                    if [ -n "$previous_next" ] && [ -d "$previous_next" ]; then
                        mv "$previous_next" .next-release
                        restart_pm2_app_with_config "$pm2_name" .next-release >/dev/null 2>&1 || true
                        warn "Previous Next.js release restored after reload failure."
                    elif [ -d .next ]; then
                        restart_pm2_app_with_config "$pm2_name" .next >/dev/null 2>&1 || true
                        warn "Previous .next build retained after reload failure."
                    fi
                fi
                return 1
        fi
    else
        echo "App not yet running in PM2. Starting now..."
        echo ""
        echo "Start mode:"
        echo "  1) npm start (recommended)"
        echo "  2) node $NODE_ENTRY"
        echo "  3) Next.js standalone"
        echo ""
        read -p "Select mode [1]: " PM2_MODE
        PM2_MODE="${PM2_MODE:-1}"

        case "$PM2_MODE" in
            1)
                if is_nextjs_app; then
                    start_pm2_next_app "$pm2_name" || { fail "Next.js PM2 start failed"; return 1; }
                else
                    run_pm2 "$pm2_name" PORT=${NODE_APP_PORT} NODE_ENV=production pm2 start npm --name "$pm2_name" --update-env -- start || { fail "PM2 start failed"; return 1; }
                fi
                ;;
            2) run_pm2 "$pm2_name" PORT=${NODE_APP_PORT} NODE_ENV=production pm2 start "$NODE_ENTRY" --name "$pm2_name" --update-env || { fail "PM2 start failed"; return 1; } ;;
            3)
                local standalone_server=".next/standalone/server.js"
                [ -f ".next-release/standalone/server.js" ] && standalone_server=".next-release/standalone/server.js"
                run_pm2 "$pm2_name" PORT=${NODE_APP_PORT} NODE_ENV=production pm2 start "$standalone_server" --name "$pm2_name" --update-env || { fail "PM2 start failed"; return 1; }
                ;;
            *) fail "Invalid mode"; return 1 ;;
        esac

        pm2_persist_startup "$pm2_name"
        ok "App started with PM2: $pm2_name (PORT=$NODE_APP_PORT)"
    fi

    if [ "$has_build_script" = "yes" ] && is_nextjs_app; then
        if run_with_progress "Verify deployed app" "$DOMAIN_PATH/tmp/.node-ready-time" next_deploy_http_ready "$NODE_APP_PORT"; then
            run_with_progress "Clean Next.js deploy backups" "$DOMAIN_PATH/tmp/.node-cleanup-time" cleanup_next_deploy_backups "$DOMAIN_PATH/public_html" || \
                warn "Some deploy backups could not be removed; cleanup will retry after the next successful deploy."
        else
            warn "App did not pass the local HTTP readiness check; deploy backups retained for recovery."
            return 1
        fi
    fi

    echo ""
    run_pm2 "$pm2_name" pm2 status "$pm2_name"

}

# ==========================================
# PM2 LOGS
# ==========================================

node_logs(){
    select_node_domain || return
    ensure_pm2 || return
    local pm2_name="$CLEAN_DOMAIN"
    if run_pm2 "$pm2_name" pm2 describe "$pm2_name" >/dev/null 2>&1; then
        run_pm2 "$pm2_name" pm2 logs "$pm2_name"
    elif [ -n "$(root_pm2_app_row "$pm2_name" "$DOMAIN_PATH/public_html")" ]; then
        warn "Showing logs from the legacy root PM2 entry; migrate it before managing the app."
        pm2 logs "$pm2_name"
    else
        fail "PM2 app not found: $pm2_name"
    fi
}

# ==========================================
# PM2 STATUS (ALL)
# ==========================================

pm2_status_all(){
    ensure_pm2 || return
    list_running_node_apps
}

# ==========================================
# ADVANCED TOOLS
# ==========================================

fix_node_permissions(){
    FIX_APP_TYPE=nodejs bash "$DOMAIN_MODULE/fix-permission.sh"
}

change_node_port(){
    select_node_domain || return
    read -p "New local app port: " NEW_PORT

    if ! [[ "$NEW_PORT" =~ ^[0-9]+$ ]] || [ "$NEW_PORT" -lt 1 ] || [ "$NEW_PORT" -gt 65535 ]; then
        fail "Invalid port"
        return 1
    fi

    if [ "$NEW_PORT" != "$NODE_APP_PORT" ] && ss -tuln 2>/dev/null | grep -q ":${NEW_PORT} "; then
        fail "Port $NEW_PORT is already in use"
        return 1
    fi

    ENV_FILE="$DOMAIN_PATH/config/domain.env"
    NGINX_CONF="/etc/nginx/conf.d/${CLEAN_DOMAIN}.conf"
    ENV_TMP="/tmp/${CLEAN_DOMAIN}.domain.env.$$"
    NGINX_TMP="/tmp/${CLEAN_DOMAIN}.nginx.conf.$$"

    confirm_action "Changing port updates Nginx and restarts the app." || return
    # Migrate while the old, configured port is still active; the migration
    # verifies the running root app against that port before any config edit.
    prepare_root_pm2_for_action || return
    assert_node_port_available "$NEW_PORT" || return
    backup_selected_node_app || return

    cp "$ENV_FILE" "$ENV_TMP" || return
    cp "$NGINX_CONF" "$NGINX_TMP" || return

    sed -i "s/^NODE_APP_PORT=.*/NODE_APP_PORT=$NEW_PORT/" "$ENV_FILE"
    sed -i "s/127\.0\.0\.1:${NODE_APP_PORT}/127.0.0.1:${NEW_PORT}/g" "$NGINX_CONF"

    if nginx -t; then
        systemctl reload nginx

        # Restart PM2 app with new port
        if command -v pm2 >/dev/null 2>&1; then
            local pm2_name="$CLEAN_DOMAIN"
            run_pm2 "$pm2_name" pm2 delete "$pm2_name" 2>/dev/null || true
            cd "$DOMAIN_PATH/public_html" || return
            NODE_APP_PORT="$NEW_PORT"
            if is_nextjs_app; then
                start_pm2_next_app "$pm2_name" || warn "Next.js PM2 restart failed"
            else
                run_pm2 "$pm2_name" PORT=${NEW_PORT} NODE_ENV=production pm2 start npm --name "$pm2_name" --update-env -- start 2>/dev/null || true
                pm2_persist_startup "$pm2_name"
            fi
        fi

        ok "Node.js port changed to $NEW_PORT"
    else
        fail "Nginx config invalid after port change"
        cp "$ENV_TMP" "$ENV_FILE"
        cp "$NGINX_TMP" "$NGINX_CONF"
        systemctl reload nginx 2>/dev/null || true
        warn "Port change rolled back."
    fi

    rm -f "$ENV_TMP" "$NGINX_TMP"
}

change_node_entry(){
    select_node_domain || return
    ensure_pm2 || return

    echo ""
    echo "Current entry: ${NODE_ENTRY:-app.js}"
    echo "Files in public_html:"
    find "$DOMAIN_PATH/public_html" -maxdepth 1 -type f \( -name "*.js" -o -name "*.mjs" -o -name "*.cjs" \) -printf " - %f\n" 2>/dev/null
    echo ""
    read -p "New entry file [server.js]: " NEW_ENTRY
    NEW_ENTRY="${NEW_ENTRY:-server.js}"

    if [[ "$NEW_ENTRY" == /* ]] || [[ "$NEW_ENTRY" == *".."* ]] || [[ "$NEW_ENTRY" == *"/"* ]]; then
        fail "Entry must be a file name inside public_html"
        return 1
    fi

    if [ ! -f "$DOMAIN_PATH/public_html/$NEW_ENTRY" ]; then
        fail "Entry file not found: $DOMAIN_PATH/public_html/$NEW_ENTRY"
        return 1
    fi

    ENV_FILE="$DOMAIN_PATH/config/domain.env"

    confirm_action "Changing entry will restart the app." || return
    prepare_root_pm2_for_action || return
    assert_node_port_available || return
    backup_selected_node_app || return

    if grep -q "^NODE_ENTRY=" "$ENV_FILE"; then
        sed -i "s|^NODE_ENTRY=.*|NODE_ENTRY=$NEW_ENTRY|" "$ENV_FILE"
    else
        echo "NODE_ENTRY=$NEW_ENTRY" >> "$ENV_FILE"
    fi

    # Restart PM2 with new entry
    if command -v pm2 >/dev/null 2>&1; then
        local pm2_name="$CLEAN_DOMAIN"
        run_pm2 "$pm2_name" pm2 delete "$pm2_name" 2>/dev/null || true
        cd "$DOMAIN_PATH/public_html" || return
        run_pm2 "$pm2_name" PORT=${NODE_APP_PORT} NODE_ENV=production pm2 start "$NEW_ENTRY" --name "$pm2_name" --update-env || {
            fail "PM2 restart failed"
            return 1
        }
        pm2_persist_startup "$pm2_name"
    fi

    ok "Node.js entry changed to $NEW_ENTRY"
}

node_health_check(){
    select_node_domain || return

    local nginx_conf="/etc/nginx/conf.d/${CLEAN_DOMAIN}.conf"
    local pm2_name="$CLEAN_DOMAIN"
    local status_code

    echo ""
    echo "Health check: $DOMAIN"
    echo "--------------------------------"
    echo "PM2 name: $pm2_name"
    echo "Entry   : ${NODE_ENTRY:-app.js}"
    echo "Port    : ${NODE_APP_PORT:-N/A}"

    # Check PM2 process
    if command -v pm2 >/dev/null 2>&1; then
        if run_pm2 "$pm2_name" pm2 describe "$pm2_name" >/dev/null 2>&1; then
            ok "PM2 process found"
            local pm2_status
            pm2_status=$(run_pm2 "$pm2_name" pm2 jlist 2>/dev/null | python3 -c "
import sys,json
try:
    apps=json.load(sys.stdin)
    for a in apps:
        if a['name']=='$pm2_name':
            print(a['pm2_env']['status'])
            sys.exit()
    print('stopped')
except: print('unknown')
" 2>/dev/null || echo "unknown")
            if [ "$pm2_status" = "online" ]; then
                ok "PM2 status: online"
            else
                fail "PM2 status: $pm2_status"
            fi
        else
            fail "PM2 process not found: $pm2_name"
        fi
    else
        fail "PM2 is not installed"
    fi

    # Check port
    if ss -ltn 2>/dev/null | grep -qE "127\.0\.0\.1:${NODE_APP_PORT}[[:space:]]|0\.0\.0\.0:${NODE_APP_PORT}[[:space:]]|:::${NODE_APP_PORT}[[:space:]]"; then
        ok "Port ${NODE_APP_PORT} is listening"
    else
        fail "Port ${NODE_APP_PORT} is not listening"
        return 1
    fi

    # Check HTTP response
    status_code=$(curl -sS -o /dev/null -w "%{http_code}" --connect-timeout 3 --max-time 8 "http://127.0.0.1:${NODE_APP_PORT}/" 2>/dev/null || echo "000")

    if [[ "$status_code" =~ ^[234][0-9][0-9]$ ]]; then
        ok "Local app responded with HTTP $status_code"
    else
        fail "Local app did not respond on http://127.0.0.1:${NODE_APP_PORT}/"
        return 1
    fi

    # Check Nginx
    if [ -f "$nginx_conf" ] && grep -q "127.0.0.1:${NODE_APP_PORT}" "$nginx_conf"; then
        ok "Nginx proxy points to 127.0.0.1:${NODE_APP_PORT}"
    else
        warn "Nginx config may not point to port ${NODE_APP_PORT}: $nginx_conf"
    fi
}

node_status(){
    echo ""
    echo "Runtime:"
    echo "Node.js : $(node -v 2>/dev/null || echo N/A)"
    echo "npm     : $(npm -v 2>/dev/null || echo N/A)"
    echo "PM2     : $(pm2 -v 2>/dev/null || echo 'Not installed')"
    list_node_domains
}

migrate_root_pm2(){
    select_node_domain || return
    command -v python3 >/dev/null 2>&1 || { fail "python3 is required"; return 1; }
    python3 "$BASE_DIR/modules/nodejs/migrate-root-pm2.py" \
        "$CLEAN_DOMAIN" "$NODE_APP_PORT" "$DOMAIN"
}

migrate_systemd_to_pm2(){
    echo ""
    echo "Migrating systemd Node.js services to PM2..."
    echo "--------------------------------"

    ensure_pm2 || return

    local migrated=0
    for env in "$DOMAINS_ROOT"/*/config/domain.env; do
        [ -f "$env" ] || continue
        APP_TYPE=$(grep "^APP_TYPE=" "$env" | cut -d= -f2)
        [ "$APP_TYPE" = "nodejs" ] || continue

        local dpath=$(dirname "$(dirname "$env")")
        local clean=$(basename "$dpath")
        local port=$(grep "^NODE_APP_PORT=" "$env" | cut -d= -f2 | tr -d '[:space:]')
        local domain=$(grep "^DOMAIN=" "$env" | cut -d= -f2)
        local old_service="${clean}-node.service"
        port="${port:-3000}"

        if systemctl is-active --quiet "$old_service" 2>/dev/null; then
            echo ""
            echo "Migrating: $domain ($old_service -> PM2)"
            systemctl stop "$old_service" 2>/dev/null
            systemctl disable "$old_service" 2>/dev/null

            cd "$dpath/public_html" || continue
            run_pm2 "$clean" pm2 delete "$clean" 2>/dev/null || true
            DOMAIN_PATH="$dpath"
            DOMAIN="$domain"
            CLEAN_DOMAIN="$clean"
            NODE_APP_PORT="$port"
            NODE_ENTRY=$(grep "^NODE_ENTRY=" "$env" | cut -d= -f2 | tr -d '[:space:]')
            NODE_ENTRY="${NODE_ENTRY:-app.js}"
            if is_nextjs_app; then
                start_pm2_next_app "$clean" || {
                    warn "Failed to start $clean via Next.js/PM2, check manually"
                    continue
                }
            else
                run_pm2 "$clean" PORT=${port} NODE_ENV=production pm2 start npm --name "$clean" --update-env -- start || {
                    warn "Failed to start $clean via PM2, check manually"
                    continue
                }
                pm2_persist_startup "$clean"
            fi
            ok "$domain migrated to PM2 (running as $clean, not root)"
            ((migrated++))
        fi
    done

    if [ "$migrated" -eq 0 ]; then
        echo "No systemd Node.js services found to migrate."
    else
        ok "$migrated app(s) migrated to PM2"
    fi
}

node_advanced_menu(){
    while true; do
        clear
        sp_header "Node.js Advanced" "Port, entry, diagnostics"
        sp_menu_grid \
            "1|Change App Port|yellow" \
            "2|Change Entry File|blue" \
            "3|Health Check / 502|green" \
            "4|Migrate systemd to PM2|cyan" \
            "0|Back|white"
        sp_prompt opt

        case $opt in
            1) change_node_port ;;
            2) change_node_entry ;;
            3) node_health_check ;;
            4) migrate_systemd_to_pm2 ;;
            0) break ;;
            *) sp_invalid ;;
        esac

        pause
    done
}

# ==========================================
# MAIN MENU
# ==========================================

while true; do
    clear
    sp_header "Node.js Manager" "Apps, PM2, deployments"
    sp_menu_grid \
        "1|Check / Update Runtime|green" \
        "2|Add Node.js Domain|green" \
        "3|List Node.js Domains|cyan" \
        "4|Running Apps (PM2)|cyan" \
        "5|Backup Node.js App|yellow" \
        "6|Deploy / Build|blue" \
        "7|Start / Ensure App (PM2)|green" \
        "8|Stop App (PM2)|red" \
        "9|Restart App (PM2)|yellow" \
        "10|View App Logs|magenta" \
        "11|Runtime / Status|cyan" \
        "12|Fix Permissions|green" \
        "13|Advanced Tools|yellow" \
        "14|Migrate root PM2 to user|cyan" \
        "0|Back|white"
    sp_prompt opt

    case $opt in
        1) nodejs_runtime_manager ;;
        2) create_node_domain ;;
        3) list_node_domains ;;
        4) pm2_status_all ;;
        5) backup_node_app ;;
        6) deploy_node_app ;;
        7) start_node_app ;;
        8) stop_node_app ;;
        9) restart_node_app ;;
        10) node_logs ;;
        11) node_status ;;
        12) fix_node_permissions ;;
        13) node_advanced_menu ;;
        14) migrate_root_pm2 ;;
        0) break ;;
        *) sp_invalid ;;
    esac

    pause
done
