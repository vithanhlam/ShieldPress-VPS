## v1.3.160 — 2026-12-24 — Faster menus, server activity controls, and WordPress cache purging

- Refresh the dashboard in place, show PHP-FPM status by installed version, and check for updates in the background. Keep quick actions responsive, return to the dashboard with 0, and exit cleanly on closed input.
- Align colored table columns and wrap long values. Stack labelled fields on narrow terminals. Improve progress indicators, estimated remaining time, and command failure messages.
- Add recent entries, literal search, and live viewing to **Tools & Utilities → View Logs**. Press q or Ctrl+C to stop following a log. View PHP-FPM logs by version, Nginx logs by domain, and system warnings.
- Record ShieldPress menu selections separately from SSH history. Add optional interactive SSH Bash command recording and auditd file events for authenticated sessions, including SFTP and SCP writes. Show source accounts, sessions, operations, paths, and results. Common credential patterns are masked in command history.
- Add **Server recording** controls for root activity and a 1–100 MiB per-file limit for SSH history and menu log rotation. Default to 10 MiB, check menu rotation every ten minutes, and retain seven compressed archives. Preserve existing recordings and leave system authentication logs and auditd retention under OS control.
- Refresh existing SSH recording hooks during upgrades without enabling disabled recording. Recalculate automatic PHP-FPM worker limits when resources recover while respecting manually configured ceilings.
- Process WordPress purge signals approximately every five seconds. Preserve requests received during an active purge, retry failed requests, and refresh installed MU plugins and cron configuration on upgrade.

## v1.3.159 — 2026-12-21 — Application cache and log maintenance, website database backups, and Meilisearch setup

- Keep the Meilisearch submenu open after successful actions, cancellations, and errors. Display website connection settings immediately after creating a key, distinguish search and CRM synchronization keys, and add a connection guide with local service health and saved-key status.
- Standardize the MariaDB and PostgreSQL manual backup menus as **Backup Database**, including confirmation and backup file details. Resolve linked databases to `/home/domains/<website>/backup/db/`; standalone databases use `/home/backup-all/`. Existing PostgreSQL schedules resolve the website path automatically on their next run, and legacy PostgreSQL backups remain listed. Keep the shared runner for Laravel and PostgreSQL Manager and include the new backup locations in remote uploads.
- Add **Clean Application Cache** and **Clean Application Logs** to Disk Manager with a preview, confirmation, and progress feedback. Install an idempotent ten-minute cleanup schedule automatically on fresh installations and upgrades; warn at 85% disk usage and reclaim stale cache at 90% and 95% on the affected filesystem. Cover npm, pnpm, Yarn, Composer, Next.js, and Laravel caches while protecting application dependencies, build output, sessions, databases, and backups. Serialize cleanup with managed Node.js and Laravel builds.
- Rotate oversized PM2 and Laravel logs at 50 MiB on healthy filesystems, 20 MiB at 90% usage, and 10 MiB at 95%. Compress stable log snapshots before truncating the active file; retain up to seven managed archives per log and expire old archives after 14 days (seven days under critical pressure). Check ShieldPress and Nginx logrotate rules every ten minutes with a 50 MiB size threshold.
- Add isolated regression coverage for cleanup thresholds, protected paths, link handling, log rotation and recovery, repeated scheduling, website backup directories, and Meilisearch menu navigation. Update the administration guide and menu reference.

## v1.3.158 — 2026-12-11 — Serve renewed TLS certificates through Nginx

- Repair managed vhosts that still serve copied certificates after Certbot renews them. Reconnect the certificate and key to the matching Certbot lineage so a reload picks up renewals.
- Recognize certificates labeled custom only when the copied certificate matches a Certbot archive fingerprint and the production ACME provider is known. Update the provider metadata and restore the original files if Nginx rejects the changes.
- Verify the upgrade and a second run on the test VPS. The 13 hostnames previously serving expired copies pass direct TLS verification.

## v1.3.157 — 2026-12-03 — Retry backups when source files change during archiving

- Retry the file archive once when GNU tar reports that a source file or directory changed during archiving and all downstream stages succeed. Discard the first archive and reuse the existing database dump for full backups.
- Preserve errors from tar, progress reporting, and gzip. A second failed attempt still fails the backup.
- Verify on the AlmaLinux 9.8 test VPS that GNU tar detects a live change to a WordPress directory and that the retry creates a readable archive containing the new file.

## v1.3.156 — 2026-11-23 — Deleting a domain stops its SSL auto-renew

- Fix `certbot renew` failing on servers where domains were deleted or moved to another host. Deleting a domain removed its vhost and files but left `/etc/letsencrypt/renewal/<domain>.conf`, so Certbot kept trying to renew a certificate whose validation now reached another server (404 on `/.well-known/acme-challenge/`). One such lineage made the whole `certbot renew` run exit 1, and the renewal of the certificates that were still hosted could be skipped or reported as failed.
- Deleting a domain (Delete FULL) now retires its Let's Encrypt/ZeroSSL certificate: the renewal file and the `live`/`archive` directories of `<domain>` and `www.<domain>` move to `/etc/letsencrypt/retired/<timestamp>/<name>/` (mode 700). Nothing is removed, so the certificate can be restored by moving the three items back. A certificate that also covers another hostname is kept and a warning is shown.
- Servers that already have leftover renewal files of deleted domains are not changed automatically; move those `renewal/<domain>.conf` files by hand, or delete and re-add them.
- Add `tests/domain-cert-retire.py`.

## v1.3.155 — 2026-11-22 — SSL auto-renew repaired on vhosts that answered 403 to ACME validation

- Fix certificates not renewing until they were about 9 days from expiry. Vhosts created before v1.3.77 deny every path containing `/.` (including `/.well-known/`), so Let's Encrypt received 403 for `/.well-known/acme-challenge/` and every webroot renewal failed. Some renewal files also pointed at a stale webroot (for example a former OpenLiteSpeed path), which Certbot cannot write to.
- Add automatic, idempotent migration `SP_20261122_ACME_RENEWAL_REPAIR` (`modules/ssl/repair-acme-renewal.sh`). For each webroot lineage it adds the shared ShieldPress HTTP-01 location to the matching vhost, points `webroot_path`/`webroot_map` at the shared ACME root, validates with `nginx -t` (every changed vhost is restored and the migration stays pending if Nginx rejects it), reloads Nginx and runs `certbot renew` for certificates that are already due. Custom ACME locations are never replaced; lineages whose `live/cert.pem` is no longer a Certbot symlink are reported for reissue instead of changed.
- New vhosts, the domain boundary migration and the `/.` deny rules now keep `/.well-known/` reachable.
- Add `tests/acme-renewal-repair.sh`.

## v1.3.154 — 2026-11-20 — Back on every selection, consistent screens, redesigned Disk Manager and quieter migration output

- Redesign every Disk Manager report (main menu 19) with the menu's boxed header and aligned 78-column layout. Disk Usage Overview shows a health status, a coloured usage bar per filesystem (green below 70%, yellow from 70%, red from 85%) with used, free and total, inode bars, and key directories ranked by size including MariaDB and PostgreSQL data and global backups. Largest Files lists the top 20 with size, date and type (archive, database dump, log, video, image), keeps the domain name visible in long paths and warns about archives and dumps stored inside sites. All Domains ranks domains by size with bars. Backup Storage shows total size, file count, free space, the newest and oldest backup with their age, categories ranked by size and a warning when the newest backup is 2 or more days old or backups exceed the remaining free space.
- Show an animated stage with an estimated duration (from the previous run, otherwise approximate) while directories are measured; the screen previously stopped at "Key Directory Sizes" with no feedback. Scans are read-only and use one file walk instead of running `du` once per file. Fix the "Top 10" titles that listed 20 files.
- Offer `0) Back` on every numeric selection: about 100 domain, database, account, backup-file, snapshot and option prompts in 60+ modules that had no way back now show `0) Back` and return on 0, and on Enter where Enter had no default. Back follows the same path as an invalid choice without the error message, so no flow changes otherwise. Two prompts that appear after work has already been done keep their explicit Skip/default instead (table prefix after a database import, start mode after a Node.js deploy). Remote storage setup stops instead of continuing when you go back from a provider or sign-in method.
- Add shared screen helpers to `core/ui.sh`: `sp_pick` (numbered list with `[0] Back`, re-asks on invalid input), `sp_pick_domain`, `sp_title`, `sp_rule`, `sp_ok`/`sp_fail`/`sp_warn`/`sp_info`/`sp_skip` and `sp_pause`. The three shared domain selectors use the picker.
- Replace 157 legacy `=====` title blocks in 91 modules with the boxed `sp_header` (screen titles) or `sp_title` (sections), with consistent capitalisation of product names (MariaDB, MySQL, PHP-FPM, HTTP/3 (QUIC), ionCube, ZeroSSL). Text written into generated scripts is unchanged, and the installer keeps its own output. Translate the Auto-guard screen to English.
- Add `tests/menu-back.py`: scans every numeric selection for a shown and handled 0, checks the documented exceptions still exist, and tests the shared picker (0, Enter, end of input, invalid input, no domains).
- Add `tests/disk-report.py`: size and bar formatting, path shortening, database dump detection, line width, the top-N scan without following symlinks, all four reports, estimate history and menu wiring.
- Stop printing a `[SKIP]` line for every migration that was already applied (17 lines on every update of an existing server). Migrations now print only when they apply a change, are not applicable for the first time, remain pending or fail. Show Patch Status still lists every migration with its state.
- Show the "Shared runtime policy migration" progress only while that migration is still pending.
- Print the numeric shortcut repair and the orphaned backup schedule cleanup only when they fail or change something; both still run on every update.
- No migration was removed or changed in behavior: servers updating from older versions still receive every migration, and applied migration IDs stay in the registry.
- Verify on the TEST.MD AlmaLinux 9.8 VPS: with every migration applied, the migration section prints only its header and "All patches processed" (exit 0). Run the restore, backup, runtime budget, server migration, Nginx worker, service update, author rule, Node.js same-branch and domain job cleanup tests, smoke and syntax checks and `git diff --check`. `tests/update-shortcut.py` fails before and after this change (its executable check fails in this environment) and was not changed.

## v1.3.153 — 2026-11-20 — Restored WordPress DB migration no longer stays pending without WordPress files

- Fix migration `SP_20261025_RESTORE_WORDPRESS_DB` staying pending on every ShieldPress update ("Some migration patches remain pending") when a WordPress domain with a restore record has no `wp-config.php`, for example WordPress files that were never installed or an archive without WordPress. There is nothing to reconnect, so the migration now skips such domains and completes. A symlinked `wp-config.php` is still rejected, and the restore menu still fails when the restored files lack `wp-config.php`.
- Show the domain and the reason when the WordPress database repair fails, instead of a generic message.
- Run service update health checks and database dumps from `/`, removing the `could not change directory to "/root"` warning printed by `psql` during PostgreSQL updates.
- Extend `tests/restore-regression.py`: a WordPress domain without `wp-config.php` is skipped twice without changes, the restore path still fails, a symlink is rejected and the failure message names the domain and reason.
- Verify on the TEST.MD AlmaLinux 9.8 VPS: the update from 1.3.151 to 1.3.152 (migration `SP_20261119_SERVICE_UPDATE_POLICY_RESCAN`), the PostgreSQL 13.23-5 to 13.23-9 same-branch update, and the WordPress migration completing for two restored test domains without WordPress files, with a repeat run skipped.

## v1.3.152 — 2026-11-19 — Service updates: false "Installed packages changed" failure and installed-branch security fixes

- Fix Apply Repository Security Updates and Apply All Same-Branch Updates always failing with "Installed packages changed during confirmation; check updates again" on servers whose DNF configuration has an `exclude=` rule matching an installed package. DNF hides excluded installed packages while `rpm -qa` lists them, so the comparison never matched although nothing had changed. Both snapshots now come from RPM, taken before the plan and before the transaction. When packages really change, the error lists them (for example `+kernel-core-5.14.0-742.el9.x86_64`).
- Allow patch and vendor backport releases of the installed branch even when that branch is not listed in `*_ALLOWED` of `config/upgrade-policy.conf`. AppStream MariaDB 10.5 and PostgreSQL 13 servers were blocked from same-branch fixes, including MariaDB 10.5.29-5 with ALSA-2026:75673 (Important, CVE-2026-44172). `*_ALLOWED` now limits branch changes only; `*_BLOCKED` patterns still block any matching release, including in the installed branch, and nginx/PHP extension modules follow the installed server branch.
- Show updates held by `*_BLOCKED` patterns in the root login notice, with version-release, and point to the policy file, instead of omitting them.
- Add automatic, idempotent migration `SP_20261119_SERVICE_UPDATE_POLICY_RESCAN` that refreshes the login notice in the background with the new policy. Read-only; no packages change.
- Extend `tests/service-updates.py`: RPM snapshots with DNF-excluded installed packages and a reported concurrent change, installed-branch policy for MariaDB 10.5, PostgreSQL 13 and PHP with BLOCKED still enforced, held-update banner output and the migration run twice. The container DNF test passes with an installed package excluded and fails on v1.3.151 code.
- Verify on the TEST.MD AlmaLinux 9.8 VPS: the scan reports MariaDB 10.5.29-3 → 10.5.29-5 with the advisory and PostgreSQL 13.23-5 → 13.23-9, and the MariaDB update succeeds with `excludepkgs=valkey*` configured, with database backup, health check, package protection and notice clearing.

## v1.3.151 — 2026-11-19 — Service update notices on root login

- Add a daily read-only check (`shieldpress-service-updates.timer`, about 05:00 with up to 2 hours random delay) for same-branch updates of Nginx, every installed Remi PHP branch, MariaDB and PostgreSQL. It uses the same branch rules, version policy and package protection as Apply All Same-Branch Updates and never changes packages. The result is cached in `/var/shieldpress/data/service-updates-status.json` (mode 600).
- Show pending updates in the root SSH login banner from that cache, without calling DNF, with the installed and available version-release, any repository security advisories (ID, severity, CVE IDs) and the exact menu path to install them. Updates from repositories that publish no security metadata, such as nginx.org, are shown as "no repository security advisory; may still fix CVEs" instead of being hidden. The banner also reports failed checks and a check older than 3 days, and shows nothing when no update is pending.
- Send a Telegram security alert (when Telegram notifications are enabled) once per newly available release; a later release notifies again.
- Clear the notice for a service right after a successful update from its Version & Security Updates menu.
- Explain in Apply Repository Security Updates that repositories without updateinfo metadata never qualify for security-only mode, even when a release fixes CVEs, and point to Apply All Same-Branch Updates. Previously nginx.org releases such as 1.31.9 were reported as "No eligible same-branch updates" with no next step.
- Report "another service update or the daily update check is running" instead of a raw `Errno 11` when two service update actions overlap; the daily check waits for an interactive update to finish.
- Add automatic, idempotent migration `SP_20261119_SERVICE_UPDATE_NOTICES` that installs and starts the timer on existing servers and runs the first check in the background, so the ShieldPress update is not delayed. New installations install the timer from `install.sh`.
- Extend `tests/service-updates.py`: notice deduplication, partial rescan after an update, banner states, the security-only hint and the migration run twice; the container DNF test scans the fixture repository and reads the fixture advisory and CVE through the DNF API without changing installed packages.

## v1.3.150 — 2026-11-18 — SSH Access: key inventory, key management, login history and command activity

- Add Security & Firewall > 16) SSH Hardening > 4) SSH Access. List every public key in every user's `authorized_keys` (and `/etc/ssh`) with an ID, type, state, last login and flags for unrestricted root keys, weak keys (RSA below 3072 bits, DSA) and keys unknown to Intrusion Guard; show key details with recent logins.
- Create, add, revoke, restore and delete keys. A new ed25519 key is generated in memory-backed temporary storage, the private key is shown once and shredded, and the public key is removed again if you do not confirm that you saved it (the old flow left the private key on the server). Revoke is reversible; every change backs up the file first, verifies the line still holds the same key, restores the SELinux context, and refuses to remove the last key while password login is off. Keys created here are registered with the Intrusion Guard baseline so they do not raise a "NEW SSH key" alert.
- Record SSH login history persistently (time, user, source IP, method, key fingerprint) from the sshd journal, including OpenSSH 9.8+ `sshd-session`, and import the existing `wtmp` history once. Data is kept 90 days in a mode-600 file; wtmp and the journal rotate, this record does not. Show it per user with first-seen-address markers.
- Add optional, opt-in command recording for interactive bash sessions over SSH (time, user, source IP, directory, command) with masking of common password forms. It does not capture output, `scp`/`sftp` or `ssh host command`, and a user with root can bypass it.
- Add automatic, idempotent migration `SP_20261118_SSH_LOGIN_HISTORY` that enables login history recording on existing servers; command recording stays off until enabled.
- Fix `/var/log/secure` and `/var/log/messages` growing without limit (481 MB and 182 MB on a production server) because logrotate kept no state for the rsyslog group and its weekly rule never fired. Add automatic, idempotent migration `SP_20261118_SYSLOG_ROTATION` that adds a `maxsize 100M` rule to `/etc/logrotate.d/rsyslog`, rotates oversized logs immediately with progress output, backs the file up, restores it if logrotate rejects the edit, and leaves servers that already have a size rule untouched.
- Tighten the Fail2ban SSH jail written by Security & Firewall > Enable Fail2ban SSH: aggressive filter mode, 5 failures within 1 hour (catches slow password guessing), ban 1 hour doubling for repeat offenders up to 1 week, and restore the previous jail file if Fail2ban rejects the new configuration. Existing jails are not changed automatically; run the menu action to apply it.
- Add `tests/syslog-rotation.sh`: reproduces the unrotated oversized log, runs the migration twice, keeps an existing size rule, rolls back a rejected edit, and checks the SSH jail and its rollback.
- Add `tests/ssh-access.sh`: real SSH logins with created, restricted, revoked, restored and deleted keys, backups and permissions, the lockout guard, history with key fingerprints and wtmp import without duplicates, command recording with secret masking, the timer lifecycle, and the migration run twice.

## v1.3.149 — 2026-11-18 — Make the PHP JIT migration check the effective value

- Fix migration `SP_20261118_PHP_JIT_OFF_FPM_CRASH_RECOVERY` (v1.3.148). It treated a PHP configuration file as repaired when it contained any `opcache.jit=0` line, but PHP uses the last occurrence of a directive: a later `opcache.jit=1255` line left JIT enabled while the migration reported success. The migration now checks the last value of `opcache.jit` and `opcache.jit_buffer_size`, rewrites the file when either is not 0, and restarts running PHP-FPM services only after a change. Repeat runs remain a no-op.
- Extend `tests/wp-fpm-crash-recovery.sh` with a duplicate-directive state (`=0` followed by `=1255`) and verify the effective PHP value is 1255 before the migration and 0 after it, twice.
- Verify the old-version-to-new-version update from 1.3.148 on the TEST.MD AlmaLinux 9.8 VPS.

## v1.3.148 — 2026-11-18 — Recover PHP-FPM worker crash loops (HTTP 502) automatically

- Fix a WordPress site returning HTTP 502 until the cache was cleared by hand. PHP-FPM workers were SIGKILLed (exit code 137) right after start while the service and socket stayed healthy, so recovery logged "PHP-FPM and domain socket are healthy; shared service restart skipped" and cleared caches that could not help. The CLI `opcache_reset()` cannot reach the PHP-FPM OPcache segment; only a PHP-FPM restart rebuilds it.
- Disable PHP JIT (`opcache.jit=0`, `opcache.jit_buffer_size=0`) for new installations and domain setups. JIT with a shared OPcache segment matched the crash loops seen in production.
- WordPress recovery now detects a crash loop of one domain's pool (3 or more SIGKILL/SIGSEGV exits within 3 minutes) and restarts PHP-FPM. If a site is still failing after the cache clear, it restarts PHP-FPM once to reset the FPM OPcache. PHP-FPM is shared by all sites, so automatic restarts are limited to one every 10 minutes and are logged with the reason.
- Add automatic, idempotent migration `SP_20261118_PHP_JIT_OFF_FPM_CRASH_RECOVERY`. It disables JIT in the distribution and source-built PHP configuration (the source build copies the distribution file), restarts running PHP-FPM services only when a file changed, and reloads the recovery daemon. Servers that enabled JIT from Optimize > PHP JIT receive JIT off once; enable it again from that menu if required.
- Add `tests/wp-fpm-crash-recovery.sh`: reproduces real worker SIGKILL crash loops and HTTP 502, verifies the restart, the rate limit, ignored crashes from other pools and old crashes, and runs the migration twice from a JIT-enabled install.

## v1.3.147 — 2026-11-13 — Simpler Node.js runtime menu, Node.js 26 default and no placeholder app

- Simplify Node.js Manager > Check / Update Runtime to: 1) Update Node.js, 2) Upgrade major version (24 / 26 LTS), 3) Check for updates again. Option 1 updates only within the installed major branch (for example 24.x stays on 24.x); a major change requires option 2 and typing `YES`. Downgrades remain blocked.
- Make Node.js 26 LTS the default for new installations. A server without Node.js receives the latest NodeSource 26.x. A server that already has Node.js is never moved to another major by the installer; it only receives same-branch updates.
- Stop creating a placeholder `app.js` and stop starting PM2 for new Node.js domains. The placeholder process kept running after Deploy / Build because `pm2 restart` retains the original launcher, so the uploaded application's `npm start` never ran. PM2 is now started only when the domain has a `package.json` start script or an existing entry file; otherwise ShieldPress explains that Deploy / Build starts the app.
- Add an automatic, idempotent repair for domains created by earlier versions. When a restart, start or deploy finds a PM2 process created by the old placeholder launcher and the application now has a `start` script, ShieldPress replaces that process with `npm start`. Existing processes started by other means, Next.js apps and running websites are left untouched, and repeat runs perform a normal restart.
- Replace the stale `Service: <domain>-node.service` line in the Add Domain summary with the PM2 process name. Legacy systemd cleanup code is unchanged.
- Add MENU-GUIDE.md, an English guide to every menu, and link it from README.md and GUIDE.md.
- Verify on a local AlmaLinux 9.8 VPS: no placeholder or PM2 process for a new Node.js domain, placeholder-to-`npm start` repair and repeat restart, a real Node.js 26.8.1 to 26.13.1 same-branch update with package locks restored, and unchanged existing Node.js and Next.js domains. Run the Node.js runtime, same-branch and major-upgrade tests, repository smoke and syntax checks and `git diff --check`. The DNF fixture tests need Docker and were updated for the new menu numbers.

## v1.3.146 — 2026-11-10 — Reliable WordPress cache purge without PHP sudo access

- Report `queued` after WordPress writes a purge request instead of claiming the cache has already been cleared. Process requests through the root-owned cron worker, normally within one minute, while keeping PHP exec disabled and open_basedir restrictions intact.
- Route post updates, unpublishing and trash actions through the same domain-scoped worker instead of attempting to unlink Nginx cache directly from PHP. Derive the cache identity from the managed site directory so URL aliases do not target a different cache directory.
- Remove the PHP exec/sudo purge path and retire ShieldPress's legacy broad cache-purge sudoers rule. Keep bounded, non-symlink signal validation and reject requests targeting another domain. WordPress users cannot modify the root worker or invoke the purge helper through sudo.
- Preserve failed purge signals for retry and propagate cache deletion failures instead of returning success. Validate worker prerequisites and report installation failures.
- Add automatic migration `SP_20261110_WP_PURGE_WORKER` to refresh installed MU plugins, restore the purge cron and enable crond. Apply the same repair to fresh WordPress installations; repeated migrations do not duplicate patch registry entries.
- Verify real Nginx HIT-to-MISS invalidation through PHP-FPM and cron on the local AlmaLinux test VPS with SELinux Enforcing. Reproduce and recover HTTP 500 caused by stale application cache, HTTP 502 caused by stopped PHP-FPM, and stale cached WordPress error pages. Verify legacy migrations twice and preserve disabled PHP auto-reload settings.
- Add purge fallback, retry, migration and VPS regression tests. Run the 26 security-boundary tests, repository smoke and shell syntax checks, PHP lint, release-signature tests and `git diff --check`. Arbitrary application/plugin failures still require diagnosis; these checks are not a complete server malware audit.

## v1.3.145 — 2026-11-10 — Keep GitHub in main menu number order

- Move 28) GitHub to the Settings row beside 27) Update ShieldPress VPS. The Applications section now retains its existing 5–10 order.
- Existing installations receive the corrected layout through the source update; no runtime migration is needed. Verify shell syntax, repository smoke checks and `git diff --check`.

## v1.3.144 — 2026-11-10 — Explicit Node.js LTS major upgrades

- Add Node.js Manager > Check / Update Runtime > 4) Upgrade Node.js major version, with Node.js 24 and 26 LTS targets. Query the latest package in the selected NodeSource branch and require explicit confirmation of the installed and target versions before changing the shared runtime.
- Keep the new action accessible when the configured repository check fails. Preserve the default Node.js 22 installer and the separate same-branch updater; block downgrades, repeated cross-major upgrades and active executables that do not match the RPM-managed runtime.
- Query through a temporary NodeSource repository and leave persistent configuration unchanged on cancellation or query/transaction failure. Require package signatures and TLS validation, disallow package erasure, verify Node.js/npm after installation, refresh runtime package locks and back up the old NodeSource configuration before saving the selected branch.
- Report partial failures without automatically downgrading or restarting PM2, applications, PHP, Nginx or databases. Administrators can then review app engine requirements, reinstall native dependencies, build and restart each Node.js application separately.
- No automatic runtime migration is required: existing installations receive the explicit menu action through the normal source update. A major-version change only runs after administrator selection and confirmation.
- Add mocked transaction/failure/menu tests and a real DNF integration test using isolated RPM fixtures in a disposable AlmaLinux 9 container. Verify 22 -> 24 -> 26, matching runtime dependencies, repository backup, preserved signature policy, refreshed version locks and blocked subsequent/downgrade transactions. Run existing runtime and same-branch regressions, repository smoke/syntax checks and `git diff --check`.

## v1.3.143 — 2026-11-10 — GitHub deployment and pnpm workspace builds

- Add Admin Menu > 28 GitHub and the `shieldpress github` shortcut, with domain selection, connection setup, public-key instructions and subsequent source updates.
- Generate one Ed25519 deploy key per application directory outside the web root, owned by the non-root domain account with private-key mode 600. Guide administrators to add a repository-scoped GitHub deploy key without write access and verify the SSH host fingerprint before connecting.
- Verify repository read access before cloning or updating. Persist per-repository SSH transport, fast-forward-only pull, disabled hooks/submodule recursion and disabled ordinary push. GitHub read-only deploy-key permissions remain the server-side write restriction.
- Refuse nonempty directories without a repository, mismatched origins, local/untracked changes, unfinished operations, detached HEAD, diverged history, incoming deletions/file type changes and additions colliding with local data. Never automatically reset, clean, build, migrate or restart applications.
- Exit the GitHub menu cleanly when terminal input closes. No migration is required: the new menu is delivered with the source update and connections are configured explicitly per domain.
- Detect npm/pnpm from project metadata, lockfiles, workspace files and scripts before deploying. Refuse incompatible `engines.node` ranges before changing dependencies or the running app; never automatically switch the shared Node.js major version.
- Prepare an exact pinned pnpm CLI under the domain user's home and include it in dependency/build/runtime paths. Install all workspace development dependencies with pnpm, preserve existing lockfiles with frozen installs and use pnpm for builds and advisory audits. Repeated deploys reuse the matching CLI; existing installations receive this repair automatically on their next deployment. Projects without a pnpm pin must provide an exact `packageManager` version if pnpm is not already available.
- Explain missing pnpm and Google Fonts build errors, deduplicate application error messages and retain the last failed build log outside the web directory.
- Add real-Git regression tests. Verify menu rendering, SSH key creation/permissions, repeated key display, preservation of existing data and deployment guards on the local AlmaLinux 9.8 test VPS. Live GitHub SSH clone/pull remains unverified until its test deploy key is registered.
- Run the GitHub regression suite, Node package-manager/build-limit tests, repository smoke tests, shell syntax checks, release-signature tests and `git diff --check` before publishing. Verify a real bounded pnpm workspace build as the non-root domain account on the local test VPS.

## v1.3.142 — 2026-11-04 — Bundler choice, silent-build stop and tsconfig restore

- Choose the Next.js bundler automatically: Turbopack on hosts with 8 GB RAM or more, webpack on smaller hosts. Override with `SHIELDPRESS_NEXT_BUNDLER=webpack|turbopack`; a flag already in the `build` script is always respected. A real deployment hung for over 30 minutes in webpack on a 192-core host while Turbopack built the same application in about 80 seconds.
- Stop a build that stays busy but produces no output or disk activity for 20 minutes (`SHIELDPRESS_BUILD_SILENT_STOP_MINUTES`, `0` disables), and explain that it is likely stuck in the bundler with a suggestion to switch bundler. Previously such a build was reported as "slow, not hung" and never stopped.
- Restore `tsconfig.json` after each build when Next.js only added the temporary build directory (`.next.candidate.*`) to `include`, so the file no longer accumulates entries. Other changes Next.js makes to the file are kept.
- Report CPU use in diagnostics as a percentage of one core instead of "of quota".
- No migration is needed: the changes are code-only and apply on the next build after the update. Existing polluted `tsconfig.json` files are not rewritten; remove stale `.next.candidate.*` lines manually or with `git checkout tsconfig.json`.
- Add regression tests for bundler selection, tsconfig restoration (reverted and preserved cases) and the silent-build stop. Run the build-limit tests, repository smoke test, shell syntax checks and `git diff --check`.

## v1.3.141 — 2026-11-04 — Handle a leftover Node.js build unit

- Before starting a build, check the fixed-name `shieldpress-node-build` systemd unit. If a previous build is still running (for example after a closed menu or lost SSH session), refuse to start a second one and print when it started and the command to stop it. If only a finished or failed unit remains, clear it and continue. Previously the build failed with "Unit shieldpress-node-build.service was already loaded" and an unhelpful message.
- No migration is needed: the change is code-only and applies on the next build after the update.
- Add regression tests for a running build, a leftover failed unit and a missing unit. Run the build-limit tests, repository smoke test, shell syntax checks and `git diff --check`.

## v1.3.140 — 2026-11-04 — Node.js build stall diagnosis and failure explanations

- Watch every Node.js production build. If it produces no output and no disk activity for 5 minutes, print a diagnosis of the cause; if a hard stall persists for 15 minutes, stop the build automatically and explain why. Thresholds: `SHIELDPRESS_BUILD_STALL_WARN_MINUTES` and `SHIELDPRESS_BUILD_STALL_STOP_MINUTES` (`0` disables auto-stop). The existing hard timeout remains.
- Diagnose from cgroup evidence: kernel OOM kills, a nearly full V8 heap with busy CPU (garbage-collection thrash), heavy swapping, processes blocked on disk I/O, idle builds waiting on network connections (with the remote hosts), and slow-but-working builds. Slow builds that are still computing are reported but never stopped.
- After any failed build, explain the cause and fix from the build output: heap limit reached, memory cap, timeout, or the first application errors (missing module, compile or type errors).
- Add `SHIELDPRESS_BUILD_HEAP_MB` to raise the build heap, validated to at most 80% of the build memory cap.
- No migration is needed: the change is code-only and applies on the next build after the update.
- Add regression tests for each diagnosis, post-mortem messages, automatic stop of an idle build and no stop for a progressing build. Run the build-limit tests, repository smoke test, shell syntax checks and `git diff --check`.

## v1.3.139 — 2026-11-04 — Compact task progress line

- On interactive terminals, long-running stages (install, build, migration) now show a single in-place status line with a spinner, elapsed time and estimated time remaining, instead of a new `[PROGRESS]` line every 10 seconds. The line is replaced by one completion message when the stage ends.
- Non-interactive output (logs, pipes, CI) keeps periodic `[PROGRESS]` heartbeat lines so recorded logs retain progress information. Command output, errors and exit status are preserved.
- No migration is needed: the change is code-only and applies on the next run after the update.
- Add a pseudo-terminal regression test for the single updating line. Run the progress tests, repository smoke test, shell syntax checks and `git diff --check`.

## v1.3.138 — 2026-11-04 — Node.js build memory scaling and dependency audit

- Scale the Node.js production build V8 heap cap with host RAM (4 GB below 32 GB, 8 GB from 32 GB, 16 GB from 64 GB) so large Next.js builds no longer fail with "heap out of memory" on big servers. Profiles for hosts up to 16 GB are unchanged.
- Allow more build CPUs on large hosts (8 from 32 GB, 16 from 64 GB RAM), always limited to the available cores.
- Run an advisory `npm audit --omit=dev --audit-level=high` after Node.js dependency installation and warn about high or critical vulnerabilities (CVE). The scan never blocks a deploy and is skipped when the registry is unreachable.
- No migration is needed: the change is code-only and takes effect on the next build after the update.
- Add regression checks for large-host heap/CPU tiers and the advisory audit step. Run the Node.js build-limit tests, repository smoke test and shell syntax checks.

## v1.3.137 — 2026-11-03 — Kernel updates without security advisory metadata

- During each enabled OS security update, also refresh and upgrade installed `kernel*` packages on hosts with kernel-core RPMs. Kernel fixes can be available before repository advisory metadata; an empty CVE query no longer prevents kernel updates.
- Preserve DNF version locks, exclusions, signature checks and enabled repository choices. Do not enable testing repositories or reboot automatically. Report running, installed and default boot kernels; surface boot-default inspection failures and remind administrators to verify the running kernel after a scheduled reboot.
- Make unavailable repositories fail the OS/kernel update steps rather than silently skipping them. Report transaction failures without claiming an automatic RPM rollback.
- Extend read-only OS audit to detect pending kernel packages independently of advisory metadata and preserve query failures.
- Add the idempotent `SP_20261103_KERNEL_UPDATE_FALLBACK` migration. The existing update hook runs the replacement OS security script on the first upgrade and subsequent updates; the OS auto-update opt-out remains respected.
- Cover system PHP, all Nginx modules and vendor MariaDB package names in managed stack exclusions. PHP, Nginx, MariaDB, PostgreSQL and Node.js retain their dedicated update flows; Roundcube retains its existing updater.
- Add regression checks for missing advisory metadata, kernel update failures, boot-default verification, containers without kernel RPMs, repeated execution and old-version migration handoff. Run service regressions, repository smoke and release-signature tests. No production kernel upgrade or reboot is performed while publishing this release.

## v1.3.136 — 2026-11-03 — Nginx mainline patch updates and OS advisory checks

- Allow Nginx 1.31 patch updates within the installed branch, including RPM epoch 2 packages. Retain branch migration, downgrade, dependency and signature guards.
- Add the idempotent `SP_20261103_NGINX_MAINLINE_POLICY` migration to repair the old stock Nginx allowlist while retaining custom policy and blocked-version rules.
- Explain when a newer same-branch repository package is excluded by upgrade policy instead of silently reporting no eligible update.
- Refresh OS advisory metadata and preserve DNF query failures; an unavailable repository must not be reported as a clean security assessment.
- OS security updates continue to run during ShieldPress updates when enabled. Kernel fixes depend on vendor repository advisories; a newly installed kernel requires an administrator-scheduled reboot. This release does not itself certify remediation of a specific CVE on a server.
- Add regression coverage for Nginx 1.31 updates, policy diagnostics, repeated migration, custom rules and OS advisory query failures. Run service update regressions, repository smoke tests and shell syntax checks.

## v1.3.135 — 2026-11-02 — Fix 403 on WordPress bulk edit

- Fix nginx answering 403 to WordPress bulk edit. The author-enumeration rule `if ($args ~* "author=")` matched `author=` anywhere in the query, including `post_author=-1` sent by bulk post updates, so the request was blocked before PHP. The rule now matches only a parameter named `author` (`(^|&)author=`); `?author=1` probing is still blocked.
- Add the idempotent migration `SP_20261102_AUTHOR_RULE_ANCHOR`, run automatically after every update: it rewrites the old rule in `/etc/nginx/snippets/security-wp.conf` and in `/etc/nginx/conf.d/*.conf`, runs `nginx -t` per file, reverts a file that fails the test and reloads nginx.
- Fix WordPress > Security > Disable author enumeration, which detected any `author=` text and so never replaced the old rule.
- Fix the `security-wp.conf` snippet's sensitive-file rule, which denied every path containing `/.` (including `/.well-known/`) and any `readme.html`/`license.txt` in subfolders. It now hides dotfiles except `/.well-known/`, `wp-config.php`, and only the root `readme.html`/`license.txt`; the same migration updates existing snippets. ACME challenges were already safe (`location ^~ /.well-known/acme-challenge/`).
- Add `tests/author-rule.sh` (rule semantics, migration, revert on a failed `nginx -t`, idempotence). Verified on an AlmaLinux 9.8 test server: before the migration `post_author=-1` returned 403; after it `post_author` returns 200, `author=1` still returns 403, `/.well-known/` is reachable, and a second run changes nothing.
- Audit the other generated nginx rules (cache-bypass maps, `location` deny rules, security headers): none match the query string, so no other legitimate WordPress request is blocked.

## v1.3.134 — 2026-11-01 — Signed releases and Auto-Update delay

- Require a maintainer signature on every update. A compromised GitHub account or repository could previously publish a malicious package with matching `shieldpress.sha256`/`shieldpress.md5` files, which Auto-Update would install as root. Releases now carry `shieldpress.manifest` (version and package SHA-256) and `shieldpress.sig`, an Ed25519 signature made on the maintainer's own machine with a private key that is never stored on GitHub.
  - `updater.sh` verifies the checksums (corrupted downloads) and then the signature (forgery) before it extracts anything. An unsigned release, a signature from another key, a manifest for another version or a modified package is refused, for manual updates and Auto-Update alike. There is no bypass switch.
  - Trusted public keys live in `/etc/shieldpress/release-keys`. They are seeded from the key shipped with the already-installed source, never from the package being downloaded. A verified package may ship an additional key (key rotation); existing keys are kept.
  - Refuse downgrades (`SHIELDPRESS_ALLOW_DOWNGRADE=1` for a deliberate rollback), so an old, validly signed, vulnerable release cannot be forced on a server.
  - `install.sh` embeds the public key and verifies the signature before installing from GitHub.
  - Add `tools/sign-release.sh` (`keygen`, `sign <version>`, `verify <version>`, `fingerprint`) for the maintainer. `sign` refuses unless the published package is byte-for-byte the content of the local git tag.
- Add an Auto-Update delay: `shieldpress autoupdate delay <hours>` or the menu item `[4]` makes a server wait 0-720 hours after a release is published before installing it, so a bad release can be noticed first. Auto-Update failures send one Telegram alert per failing version and show the updater's reason.
- Add the idempotent migration `SP_20261101_RELEASE_SIGNING`, run automatically after every update, which installs the release key on existing servers. This update from v1.3.133 is the last one installed without a signature check; every later update is verified.
- Add `tests/release-signing.sh` (valid, tampered, wrong-key, missing, replayed and edited-manifest releases, key bootstrap and rotation, ordering of the checks). Run repository smoke tests, Bash syntax and whitespace checks.
- Release signing key fingerprint (SHA-256 of the DER public key): `5438cf485340ca0612118c27cb1bcbdfb5b27075593c1d0e781a0f950b0c0df4`.
- Release procedure: push the tag, wait for the workflow, then run `tools/sign-release.sh sign <version>` on the maintainer's machine. Until a release is signed, servers refuse it.

## v1.3.133 — 2026-11-01 — Auto-Update and a complete quick-command list

- Add Auto-Update. `shieldpress autoupdate` (also Core Server > Update > `[3] Auto-Update`) turns scheduled ShieldPress VPS updates on or off and sets the frequency (daily, weekly on a chosen weekday, or monthly on day 1-28) and the time of day in server time. CLI forms: `on`, `off`, `status`, `run` and `set <daily|weekly|monthly> <HH:MM> [weekday|day]`.
  - Auto-Update is off by default. Settings live in `/etc/shieldpress/autoupdate.conf` and the schedule in `/etc/cron.d/shieldpress-autoupdate`, so both survive updates; the installer and the migration restore the schedule when it is enabled.
  - The scheduled runner uses the existing updater (checksum verification, backup, health check and automatic rollback), installs only a strictly newer version, takes a lock against overlapping runs, logs to `/var/shieldpress/logs/autoupdate.log` and records the last result shown in the menu. A failed update sends a Telegram `server_alert`.
- The quick-command list (`shieldpress help` and the SSH login banner) now shows the full command for every shortcut: `shieldpress menu (1)`, `shieldpress update (2)`, `shieldpress cache (3)`, `shieldpress domain (4)`, `shieldpress ssl (5)`, `shieldpress backup (6)` and `shieldpress autoupdate`, and the login banner shows the Auto-Update state. Both screens read one list in `core/quick-commands.sh`.
- Restore the numeric shortcuts `3` (cache), `4` (domain), `5` (ssl) and `6` (backup) beside `1` and `2`; the installer, updater and migration install them, replacing the retirement of `3`-`6` from earlier releases.
- Add the idempotent migration `SP_20261101_QUICK_COMMANDS_AUTOUPDATE`, run automatically after every update: it replaces `/etc/profile.d/shieldpress.sh` with a thin hook so existing servers get the new login banner, and restores an enabled Auto-Update schedule.
- Verify on a disposable AlmaLinux 9.8 server: migration step, numeric shortcuts `2`-`6`, login banner, `autoupdate on|off|set|status|run`, cron entry with its SELinux context, input validation and the no-downgrade check.
- Add `tests/autoupdate.sh` (schedule rendering, validation, enable/disable, banner and an English-only check). Run repository smoke tests, Bash syntax and whitespace checks.
- Publish the release archive with SHA-256 and MD5 checksum assets through the existing GitHub Actions workflow.

## v1.3.132 — 2026-11-01 — WordPress updates: plugin/theme from a ZIP file, clearer core output

- Add WordPress > Updates actions `[5] Plugin from a local ZIP file` and `[6] Theme from a local ZIP file`: update or install one plugin/theme package on one website or on all WordPress websites without going through wordpress.org.
  - The ZIP is validated first: it must be a valid archive with a single top-level folder, no unsafe paths and a plugin (`Plugin Name`) or theme (`Theme Name`) header. Slug, name and version are read from the file.
  - A preview lists every website with `installed -> ZIP version`, flags same-version replacements and downgrades, and shows sites that cannot be read. Websites where the package is not installed are skipped unless you choose to install it there (left inactive).
  - The package is installed with `wp plugin|theme install --force` from a staged, site-readable copy that is removed afterwards. The installed version is read back and a mismatch is reported as a failure. The existing pre-update backup, per-site failure isolation and summary apply.
- Core updates now check for a newer version first. Websites already on the latest version print `WordPress core is already the latest version` instead of `Updating WordPress core...` followed by `WordPress is up to date`; the database upgrade check still runs.
- Use a dedicated WP-CLI cache directory (`/var/cache/shieldpress/wp-cli/<user>`) to remove the `Failed to create directory .../.wp-cli/cache/` warning.
- Every update action now prints a cache-clearing stage and clears the object cache, the site's FastCGI page cache and reloads PHP-FPM after core, plugin, theme and ZIP updates.
- New feature and output fixes only: no migration is required for existing installations.
- Extend `tests/wordpress-update-regression.py` (ZIP validation, staging, preview, skip/install-new, downgrade and version mismatch handling, up-to-date core) and verify on a disposable AlmaLinux 9.8 server with a real WordPress site. Run repository smoke tests, Bash syntax and whitespace checks.
- Publish the release archive with SHA-256 and MD5 checksum assets through the existing GitHub Actions workflow.

## v1.3.131 — 2026-10-31 — Intrusion Guard, Telegram intrusion alerts and SSH login toggles

- Add Security Center > `[22] Intrusion Guard`, which detects account takeover and backdoor installs such as an unknown sudo user created outside the OS, then used to edit `sshd_config` and run a remote install script:
  - Save a baseline of login users, sudo members, `NOPASSWD` entries, SSH key fingerprints, `sshd_config`, shell profiles and cron/systemd units; report anything new as CRIT/WARN.
  - Flag extra UID 0 accounts, empty passwords, users with no `useradd` log (created through a console, rescue mode, provider panel or guest agent), console (`tty`/`ttyS`/`hvc`) logins, console autologin, SSH logins by users outside the baseline and a running `qemu-guest-agent`.
  - Scan persistence locations, command history, open connections and processes for known indicators (`vibepass.us`, `79.124.56.242`, `SERVER_ID=81144`, "Linux Panel", plus your own list in `/etc/shieldpress/intrusion-ioc.list`), processes running from `/tmp`, `/dev/shm` or deleted files, and `curl|sh` in cron/systemd.
  - Run a scheduled scan every 5 minutes and 1 minute after boot; a CRIT result turns the Security Center header to `CHECK` and adds an alert line.
  - Lock a suspicious user (password, shell, expiry, SSH keys, sudo, sessions) after confirmation, with an evidence backup and without deleting the account; disable and mask `qemu-guest-agent` after confirmation.
- Add a realtime watch service (`sp-intrusion-watch`) that sends Telegram `security_alert` messages for: every SSH or console login (user, source IP and reverse DNS, method, key fingerprint, baseline status, sudo rights, new-IP flag and open sessions), new users, additions to `wheel`/`sudo`, password changes, and `sudo` from unknown users or with sensitive commands.
- Alert on abnormal traffic: inbound/outbound bandwidth and ESTABLISHED/SYN-RECV connection counts above an absolute limit or a multiple of the learned normal level, with top IPs, targeted ports and CPU processes. Thresholds live in `/etc/shieldpress/intrusion-guard.conf` and can be changed from the menu; alerts are rate limited.
- Rework the Security Center status panel: aligned label/value columns, a right-aligned `OK`/`CHECK` badge, aligned `ALERT`/`WARN` lines, and a fix for the IP rules counter printing `0` twice.
- Rework SSH Hardening: `[2]` toggles `PermitRootLogin` (`yes` ⇄ `prohibit-password`, so root can still log in with an SSH key), `[3]` toggles `PasswordAuthentication`, `[4]` creates or adds a root SSH key. Before any toggle the root `authorized_keys` is checked; without a key the menu offers to generate one (private key shown once, saved only after confirmation) or to paste a public key. Changes are applied to `sshd_config.d` drop-ins too, validated with `sshd -t` and rolled back when sshd fails to restart.
- New feature only: no migration is required for existing installations. Intrusion Guard and the realtime watch are opt-in.
- Add `tests/intrusion-guard.sh` (unprivileged): login, console, `useradd`, `wheel`, `sudo` and filter alerts, the SSH option setter, a scan run and an English-only check. Run repository smoke tests, Bash syntax and whitespace checks.
- Publish the release archive with SHA-256 and MD5 checksum assets through the existing GitHub Actions workflow.

## v1.3.130 — 2026-10-31 — Change DB password and salt keys from WordPress Manager

- Add WordPress Manager > `[11] Change DB Password / Salt Keys` for a selected domain: change the database password, regenerate the eight `wp-config.php` salts/security keys, or both.
- The DB password change updates every MariaDB host entry of the site user, verifies the login with the new password, then updates `wp-config.php`, `domain.env` and `db.txt`. PostgreSQL domains are limited to the salt option.
- Missing salt constants are added to `wp-config.php`; values are written without shell or PHP quoting issues. Regenerating salts logs every user out, which the prompt states before running.
- Back up `wp-config.php` first and roll back automatically (file restored, MariaDB password reverted) when the connection test fails or the edited file does not pass `php -l`. Keep the file at mode 600 with its original owner, then reload PHP-FPM.
- New feature only: no migration is required for existing installations.
- Add `tests/wp-rotate-secrets.sh` (disposable AlmaLinux 9 test server, WordPress domain with MariaDB): DB-only, salts-only and combined runs, MariaDB login with the new and old password, `domain.env` sync, syntax, permissions and owner, appending of a missing salt, and rollback on failure. Run repository smoke tests, Bash syntax and whitespace checks.
- Publish the release archive with SHA-256 and MD5 checksum assets through the existing GitHub Actions workflow.

## v1.3.129 — 2026-10-30 — Clear stale FastCGI cache after PHP 502 recovery

- Fix WordPress sites staying on an error page after PHP-FPM returned from a 502: the cached error page kept being served until the cache was cleared by hand.
- WordPress Auto-Recovery now also fetches each site's URL like a visitor (no query string, so the FastCGI cache is not bypassed). When an error page (HTTP 50x, critical error, database connection error, 502/503/504 text) is served from cache while PHP is healthy, it purges only that domain's cache. PHP-FPM is not restarted and the per-domain cooldown does not apply.
- Add 502 Bad Gateway, 503 and 504 page text to the error signatures the recovery scan recognises.
- PHP-FPM Auto-Reload now purges the FastCGI cache of every domain on the restarted PHP version after a successful restart and logs each purge. Add the non-interactive `auto-reload-php.sh --refresh` that regenerates the checker of an enabled auto-reload and never enables a disabled one.
- Existing installations are repaired automatically during the update migration (`SP_20261030_WP_CACHE_RECOVERY`): the PHP-FPM auto-reload checker is regenerated and a running recovery daemon is restarted to load the new code. The step is idempotent, reports pending failures for retry and appears in Patch Status.
- Translate the touched legacy comments in `wp-auto-recovery.sh` to English.
- Add `tests/wp-cache-recovery.sh` (disposable AlmaLinux 9 test server, WordPress domain with FastCGI cache): stale error cache purged while PHP is healthy, healthy cached page left alone, 502 → restart → cache purged, old-version-to-new-version migration, repeat execution and a disabled auto-reload staying disabled. Run repository smoke tests, Bash syntax and whitespace checks.
- Publish the release archive with SHA-256 and MD5 checksum assets through the existing GitHub Actions workflow.

## v1.3.128 — 2026-10-30 — Guided server stack install from the bootstrap

- Ask `Install the server stack now? [Y/n]` after the bootstrap installs the toolkit, reading the answer from the terminal also when piped (`curl ... | bash`). The stack installer receives terminal input instead of the curl pipe. Servers with an installed stack are not reinstalled; failures report the exit status and the retry path (`shieldpress` → [1] Install Stack).
- Support unattended answers with `SHIELDPRESS_INSTALL_STACK=yes|no`; runs without a terminal (e.g. cloud-init) install only the toolkit and print the next step.
- Fix the non-root re-run when piped: `$0` is not a script file there, so the bootstrap now fetches itself from the configured GitHub source and re-runs with `sudo`, keeping prompts on the terminal. Report a clear root requirement when `sudo` is unavailable.
- Show loading indicators with approximate estimates for the package download and extraction.
- Correct the README and guide: the installer runs in two stages (toolkit, then the optional server stack), document the one-line and `sudo` forms and unattended installs.
- Fresh installs only; existing installations are unaffected and need no migration.
- Add `tests/bootstrap-install.sh` (disposable AlmaLinux 9): piped root install without a terminal, terminal prompt while piped (answer `n`, default `Y` launches the stack installer), existing stack, unattended answer, piped `sudo` re-run and missing `sudo`. Run repository smoke tests, Bash syntax and whitespace checks.
- Publish the release archive with SHA-256 and MD5 checksum assets through the existing GitHub Actions workflow.

## v1.3.127 — 2026-10-30 — Roundcube security updates and OS security patches

- Raise the Roundcube offline fallback from 1.7.3 to the 1.7.5 security release. Roundcube 1.7.4/1.7.5 (1.6.19/1.6.20) fix zero-click stored XSS via TNEF, IMAP command injection, mail header injection, session object injection, SSRF and CSRF bypasses.
- Verify every Roundcube download against SHA-256: the GitHub release digest, or the pinned hash for the offline fallback. Refuse unverified packages.
- Add Email > Webmail > `[5] Update Roundcube`: back up `/var/www/webmail`, run upstream `bin/installto.sh` (keeps config and SQLite data, applies schema updates), remove the installer directory and restore the backup automatically on failure. Branch upgrades (e.g. 1.6 → 1.7) require explicit confirmation.
- Update existing webmail installations automatically during the ShieldPress update migration to the newest verified release of their installed branch. The step is idempotent, never crosses branches and reports pending failures for retry.
- Apply security-only OS updates (`dnf upgrade-minimal --security`) during every ShieldPress update instead of a full `dnf update`. Nginx, PHP, MariaDB, PostgreSQL and Node.js stay excluded and keep their Upgrade Manager backup and policy path. Keep Valkey on its installed major branch and restart it only when its package changed. Report services and reboots needed for updated libraries without restarting them. Opt out with `OS_SECURITY_AUTO_UPDATE="no"` in `config/upgrade-policy.conf`.
- Show loading indicators with estimates for Roundcube backup, download and update, and for OS security transactions; DNF output is logged to `os-security.log`.
- Webmail info and the CVE audit report Roundcube versions below their branch security release, and the CVE audit shows the Valkey version.
- Add `tests/webmail-os-security.sh` (disposable AlmaLinux 9): 1.7.3 → 1.7.5 update with config, permission and installer checks, repeat execution, 1.6 branch retention, failed-update restore, checksum refusal, OS security apply/repeat with Valkey 8.0.10 and policy opt-out. Run repository smoke tests, Bash syntax and whitespace checks.
- Publish the release archive with SHA-256 and MD5 checksum assets through the existing GitHub Actions workflow.

## v1.3.126 — 2026-10-29 — Numeric update shortcut

- Add `2` as a shell command for `shieldpress update`, preserving normal update confirmation and the `1` admin menu shortcut.
- Install both command paths on new servers and automatically repair them from newly installed migration code, including the first upgrade launched by an old updater. Retry pending failures safely.
- Verify argument forwarding, exit status, old-updater handoff, repeated repair and failure reporting; run repository smoke and shell syntax checks.

- Publish the release archive with SHA-256 and MD5 checksum assets through the existing GitHub Actions workflow.

## v1.3.125 — 2026-10-29 — Separate domain synchronization keys

- Add independent create/show/revoke options for domain-scoped CRM synchronization keys with explicit product sync permissions. Label the creation option "Create Key". Preserve existing search-only keys and their menu numbers.
- Store CRM credentials separately in domain settings and accept them in the literal settings reader. Updated installations receive the new menu through source replacement without elevating existing credentials.
- Cover existing settings, index scope, permissions, failed creation, cancelled rotation, successful rotation, repeat creation and independent revocation with an isolated API stub.

- Publish the release archive with SHA-256 and MD5 checksum assets through the existing GitHub Actions workflow.

## v1.3.124 — 2026-10-27 — Repair RPM module updates and animate PostgreSQL backups

- Accept numeric RPM versions with prerelease and snapshot suffixes such as `2.0.6~RC1` and `1.0.0~rc` during service update checks.
- Apply the server branch policy to independently versioned PHP PECL extensions and Nginx modules. Retain DNF dependency resolution, cross-stack isolation, core branch restrictions and downgrade protection.
- Automatically verify the updated service checker through a retryable, idempotent source migration without changing installed service packages.
- Replace PostgreSQL backup messages printed every five seconds with a single-line spinner refreshed every 0.2 seconds, remaining-time estimates and output size. Calibrate estimates from successful dumps, keep cron logs quiet and preserve stdout for the backup path. Existing callers receive the fix through source replacement.
- Cover RPM suffixes, extension/module updates, blocked branches and downgrades, migration handoff/repeat execution, terminal animation and estimate overruns, failed-dump cleanup and backup retention. Run backup regressions, cross-stack archive checks, repository smoke tests, Bash syntax and whitespace checks.
- Publish the release archive with SHA-256 and MD5 checksum assets through the existing GitHub Actions workflow.

## v1.3.123 — 2026-10-26 — Exclude deployment staging from domain boundary migration

- Skip real deployment workspace directories matching `.deploy-<name>-YYYYMMDD-HHMMSS` while scanning the active domain registry. Leave staging contents, ownership and permissions untouched and exclude them from trusted domain backup jobs.
- Automatically retry the existing pending security migration during upgrade; continue rejecting symlinks and unrecognized invalid domain entries.
- Test pending-error recovery, repeated execution, staging preservation across supported stack names and unsafe entry rejection. Run security regressions, repository smoke tests, Bash syntax and whitespace checks.
- Publish the release archive with SHA-256 and MD5 checksum assets through the existing GitHub Actions workflow.

## v1.3.122 — 2026-10-26 — Repair legacy writable Nginx configuration permissions

- Automatically remove group/other write access from root-owned regular Nginx configuration files before pending domain boundary migration continues, including legacy mode `666` vhosts. Preserve configuration content during permission repair and retain Nginx validation and rollback for source protection changes.
- Require a trusted configuration directory and reject symlinks, hardlinks, special files and unexpected owners. Repair the opened file descriptor without following links or changing ownership.
- Cover legacy permission repair, failed validation followed by retry, repeat execution and unsafe path rejection in security regressions. Run repository smoke tests, Bash syntax and whitespace checks.
- Publish the release archive with SHA-256 and MD5 checksum assets through the existing GitHub Actions workflow.

## v1.3.121 — 2026-10-26 — Retry security migration for legacy digit-leading users

- Accept digit-leading application usernames generated from legacy domain names, including `1618art_com`. Continue rejecting root, UID-zero accounts, numeric-only identifiers and unsafe username characters.
- Reuse the automatic pending domain boundary migration on upgrade; preserve account names and domain settings, recover recognized disabled backup schedules and clear pending errors after successful repair.
- Test pending migration recovery and repeated execution, account validation and settings preservation. Security regressions, repository smoke tests and Bash syntax checks pass.
- Publish the release archive with SHA-256 and MD5 checksum assets through the existing GitHub Actions workflow.

## v1.3.120 — 2026-10-26 — Accept managed Meilisearch settings during domain security repair

- Allow the five `MEILI_*` settings written by the Meilisearch key menu in the literal domain settings reader. Existing installations automatically retry pending domain privilege boundary repair during update without rewriting credentials or bypassing security validation.
- Include the unsupported setting name in validation errors when it is a safe identifier; never include its value.
- Test legacy settings migration and repeated execution, credential preservation and private diagnostics. Run security regressions, repository smoke tests, Bash syntax and whitespace checks.
- Publish the release archive with SHA-256 and MD5 checksum assets through the existing GitHub Actions workflow.

## v1.3.119 — 2026-10-26 — Preserve disabled Nginx access logs during cache migration

- Fix v1.3.118 cache migration adding `shieldpress_perf` to `access_log off;`, which Nginx rejects as an invalid parameter. Add the performance format only to enabled logs without an explicit format or options; retain disabled logs and custom logging settings.
- Repair the exact malformed disabled-log directive if retained and retry shared runtime/cache repair through a new, idempotent migration marker. Keep configuration validation, backups and rollback; a failed repair remains pending.
- Add regression fixtures with static/robots disabled logs and custom formats, repeat execution and malformed-directive repair. Validate migrated directives with real Nginx/PHP-FPM, cache behavior, upgrade retry/rollback, repository smoke tests, Bash syntax and whitespace checks.
- Publish the release archive with SHA-256 and MD5 checksum assets through the existing GitHub Actions workflow.

## v1.3.118 — 2026-10-26 — Share PHP capacity and unify WordPress Nginx caching

- Share a memory- and CPU-based PHP-FPM child budget across installed Remi branches using global `process.max` and bounded per-pool concurrency. Retain lower custom limits, users, sockets, PHP settings and process-manager modes; validate before reloading previously active services and restore configuration on failure.
- Use the policy in installation, domain creation/PHP changes, PHP optimization, automatic RAM optimization, emergency pool rebuilding and legacy/new source migrations. Stop legacy migrations from overwriting lower limits. Retain the existing database and per-request PHP memory configuration during migration.
- Unify WordPress creation and cache enable/disable around a transactional cache helper. Bypass authenticated, session, query, POST and sensitive endpoint traffic, honor upstream cache controls, enable regeneration locks, retire old cache keys and add cache/timing fields to managed access logs. Do not enable WordPress page cache for new generic PHP, Laravel or Node.js domains; leave unrecognized custom cache blocks pending for review.
- Reduce per-site cache metadata zones to 2 MiB and budget disk cache targets across domains. Keep disabled cache data for recovery rather than deleting it during a configuration change.
- Limit warmup to one VPS job and two concurrent URLs, stop launching work under CPU/RAM pressure, and stagger only legacy generated midnight daily schedules with private crontab backups. Remove page-cache dropping from automatic RAM optimization.
- Add retryable, idempotent upgrade repair with configuration rollback and document limits, backups and recovery. Verify real Nginx/PHP-FPM cache HIT/bypass and private-response behavior in an isolated container, regression checks for budgets, stack isolation, rollback, schedules and old-updater handoff, existing security/restore checks, smoke tests, Bash syntax and whitespace. Production resource savings are not measured by these tests.
- Publish the release archive with SHA-256 and MD5 checksum assets through the existing GitHub Actions workflow.

## v1.3.117 — 2026-10-26 — Bound Nginx worker memory allocation

- Replace unbounded automatic workers and CPU-multiplied connection allocation in installation and optimization with a shared policy: at most 16 workers and 16,384 connections per worker. Smaller hosts retain proportionate limits.
- Automatically repair existing installations through a retryable migration, retaining lower custom limits. Back up the configuration, validate with `nginx -t` before reload, restore the file on validation or reload failure, and leave unsuccessful migrations pending.
- Explicitly install the Python runtime used by the shared Nginx worker helper.
- Validate CPU profiles from 1 to 192 cores, custom limits, repeat execution, configuration validation and reload failures, and old-updater migration handoff/retry. Run repository smoke tests, Bash syntax checks and whitespace checks. Live VPS memory usage is not measured by these local checks.
- Publish the release archive with SHA-256 and MD5 checksum assets through the existing GitHub Actions workflow.

## v1.3.116 — 2026-10-26 — Repair missing versionlock configuration and menu layout

- Fix `No section: 'main'` when service update checks run without complete versionlock configuration. Allow read-only version and advisory checks while retaining the protection requirement for package updates.
- Install a missing versionlock dependency and repair missing configuration through an automatic, retryable migration. Retain existing custom lists and exclusions; initialize a missing list from installed service RPMs. Expose Repair Package Protection in all four service update menus and respect explicitly disabled protection.
- Read installed PHP branches directly from RPM before selection. Check Nginx, PHP, MariaDB and PostgreSQL with absent configuration and lock lists, verify repeated repair and retain existing update safety checks.
- Render long menu labels in a single column and stack long header subtitles, fixing joined options and overflowing borders across the shared menus.
- Validate unit regressions, rendered menu labels, migration retry/handoff, smoke and Bash syntax checks, and real AlmaLinux DNF fixture transactions including cold dependency installation and missing-configuration checks for all four services.
- Publish the release archive with SHA-256 and MD5 checksum assets through the existing GitHub Actions workflow.

## v1.3.115 — 2026-10-26 — Add service version and security update menus

- Add Version & Security Updates to Nginx, PHP, MariaDB and PostgreSQL menus; route legacy Upgrade Manager entrypoints through the same conservative flow.
- Display installed RPM versions, resolved update transactions and repository security advisories with CVE references. Offer security-filtered or general updates within the installed compatibility branch and configured policy; explicitly report incomplete advisory coverage.
- Resolve using DNF, reject removals, downgrades and changes to other managed stacks, and check repository signature policy before executing the reviewed transaction. Preserve persistent locks during resolution and refresh them after transactions, including failures.
- Back up configurations and databases before applying packages, retain private recovery artifacts, restart and validate previously active services, and retain inactive Nginx/PHP service state. Block automatic major migrations and managed PHP source overrides; do not automatically restore live databases after a failed update.
- Show stage-specific terminal loading and approximate ETA without obscuring confirmation prompts. Refresh service locks atomically while preserving unrelated locks and explicit version exclusions.
- Enable the menus on existing installations through a retryable, idempotent source migration. Cover migration handoff, repeat execution, backup/signature/transaction/lock/restart failures and service recovery.
- Test real DNF transactions on AlmaLinux 9 using isolated RPM and advisory fixtures for all four services, including unchanged upstream versions with security release backports, unapproved branches, cross-stack isolation and restored versionlocks. Service health is simulated in the RPM fixture tests.
- Publish the release archive with SHA-256 and MD5 checksum assets through the existing GitHub Actions workflow.

## v1.3.114 — 2026-10-26 — Update Node.js within the installed major branch

- Add an explicit same-branch runtime update option: select the newest available version in the installed major branch, confirm the exact target, update only that Node.js package version, refresh package protection and verify the result.
- Retain repositories, the Node.js 22 LTS installer and downgrade protection. Do not upgrade npm independently or restart all PM2 applications. Show loading and an approximate ETA during package updates.
- Automatically verify the updated helper on existing installations through a retryable, idempotent migration; retain runtime packages until an administrator confirms an update.
- Cover multiple repository branches, Node.js 22 and 26 updates, repeat execution, cancellation, unavailable candidates, package and lock failures, post-update verification and old-source migration handoff.
- Validate real DNF transactions on AlmaLinux 9 using isolated RPM fixtures: update 26.5.0 to 26.12.1 with a matching dependency, ignore the available 27.x branch, restore version locks and retain downgrade protection. Run repository smoke and shell syntax checks.
- Publish the release archive with SHA-256 and MD5 checksum assets through the existing GitHub Actions workflow.

## v1.3.113 — 2026-10-26 — Show deletion and malware scan progress

- Ask whether to back up files and configuration before full domain or source-only deletion; Enter defaults to Yes and `n` skips the backup. Keep deletion blocked when a requested backup fails.
- Show animated terminal loading and approximate ETA for backup, scheduled-job cleanup, database deletion, source deletion and configuration cleanup; reuse successful stage timings when available.
- Show YARA scan stages, processed/total candidate files and a throughput-based ETA; surface errors, retain partial reports after interruption and keep the menu open for findings and failed scans.
- Document loading and estimated-time feedback as the convention for future processing tasks. Existing installations receive these changes through the normal source update; no stored configuration or service migration is required.
- Validate on AlmaLinux 9.8 with real YARA: 13 scanner regressions, 9 deletion/progress checks, smoke tests and a terminal scan of 401 files across WordPress, Laravel, Node.js and PHP fixtures.
- Publish the release archive with SHA-256 and MD5 checksum assets through the existing GitHub Actions workflow.

## v1.3.112 — 2026-10-25 — Recover orphan migration paths safely

- Remove only unchanged log links and empty configuration directories created by a failed import, retaining website files, databases and recovery reports.
- Automatically retain proven empty SSL directories and dangling log links from older failed imports in private recovery storage during updates and retry preparation. Require a matching failed destination report, removed domain/account, trusted paths and no active Nginx references; preserve nonempty TLS directories and unrelated resources.
- Re-run storage preparation for installations with the older patch marker; cover repeated repair, skipped active sites, unrelated paths and real Nginx failure cleanup in regression and integration tests.
- Publish the release archive with SHA-256 and MD5 checksum assets through the existing GitHub Actions workflow.

## v1.3.111 — 2026-10-25 — Copy and confirm migration websites individually

- Complete export, transfer, preflight, import and verification for one website before starting the next; save each result immediately and offer Y/N continuation after failures.
- Replace typed copy phrases with default-No Y/N confirmations, highlight warnings and failures, and separate numbered VPS selection, pairing methods and website progress.
- Show destination command errors without misclassifying them as SSH failures; include Nginx validation details and avoid DNS cutover advice when no copy passed checks.
- Select the explicit safe archive extraction filter on Python versions and AlmaLinux security backports that provide it.
- Omit redundant default IPv6 socket options from new imported virtual hosts to avoid Certbot `ipv6only=on` collisions with existing sites; block incompatible dual-stack policies during preflight.
- Publish the release archive with SHA-256 and MD5 checksum assets through the existing GitHub Actions workflow.

## v1.3.110 — 2026-10-25 — Align migration menus with the shared UI

- Render Server Migration and SSH connection menus through the existing shared header, sections, colored two-column menu and Select prompt; shorten role guidance while retaining explicit source/destination labels and copy confirmations.
- Publish the release archive with SHA-256 and MD5 checksum assets through the existing GitHub Actions workflow.

## v1.3.109 — 2026-10-25 — Copy selected websites safely between VPSs

- Label the local Client/controller, original Source A, new Destination B and remote SSH server throughout menus, pairing and copy confirmations; show both website-data and SSH directions with hostnames/server IDs before website selection.
- Replace legacy Server Migration with a guided SSH copy workflow for one, multiple or all websites, plus offline export/import and destination verification.
- Pair VPSs once using automatically generated per-server/per-direction Ed25519 keys and reuse pinned saved connections. Authorize only a restricted migration gateway, expire grants after seven days, support console pairing and precise revocation/key rotation, and preserve existing administrator SSH access.
- Verify server identity, package SHA-256, archive paths, destination resources, compatible runtimes, Nginx dependencies and batch conflicts before provisioning; refuse every existing destination website/database/account instead of overwriting it.
- Copy complete application files, managed MariaDB/PostgreSQL databases, PHP pools, Nginx configuration and referenced TLS material; build applications as their isolated accounts and install per-user PM2 services.
- Check database authentication, service health, PHP extensions, permissions and destination HTTP/HTTPS, including a unique local-only vhost probe that rejects responses from the old default server during Nginx reload. Preserve HTTP password protection and isolate copied TLS helper configuration from existing destination policies. Preserve source data, failed destination copies and private recovery reports; keep background jobs disabled until reviewed at cutover.
- Preserve legacy migration packages through an automatic, retryable update hook and store new migration artifacts outside the source tree.
- Remove the manual Migrate Paths menu entry; path compatibility remains part of startup/update processing.
- Add isolated safety regressions and disposable integration coverage using real SSH, database and web services; document operator cutover work and validation limits in SERVER-MIGRATION.md.
- Publish the release archive with SHA-256 and MD5 checksum assets through the existing GitHub Actions workflow.

## v1.3.108 — 2026-10-25 — Retry domain boundary migration safely

- Accept and validate the `SSL_TYPE` setting written by ShieldPress SSL installers so existing domains with certificates pass the root-boundary migration.
- Restore recognized backup schedules that were safely disabled by an earlier failed migration attempt, rebuilding root-owned wrappers from literal settings while preserving their schedules.
- Add regressions for supported SSL provider metadata and recovery of disabled legacy backup jobs.
- Publish the release archive with SHA-256 and MD5 checksum assets through the existing GitHub Actions workflow.

## v1.3.107 — 2026-10-25 — Protect application-to-root boundaries

- Protect domain parents, control configuration and managed backups consistently across creation, isolation, deployment and repair; parse domain settings as literal data with identity and path validation.
- Package releases with numeric root ownership and normalize staged source before loading it, preventing build UID/GID ownership from reaching root-executed code.
- Replace per-domain generated backup implementations with a fixed runner and private centralized wrappers; migrate existing schedules without executing old script bodies and report unsupported jobs as pending.
- Remove backup `eval` and argument splitting, constrain custom targets, preserve arbitrary filenames with null-delimited lists, and validate restore archives before replacing website files. Full website packages contain complete source snapshots so restore cannot discard unchanged files from an incremental package.
- Restrict cache signals and callers to their originating domain, protect executable uploads and sensitive source paths before PHP routing, and extend report-only YARA coverage for indirect loaders.
- Add isolated security and upgrade regressions; document migration behavior, compatibility changes and attribution limits in `SECURITY-BOUNDARY-REVIEW.md`.

## v1.3.106 — 2026-10-25 — Check Node.js updates and prevent automatic downgrades

- Show the installed Node.js version, repository candidate, and configured Node.js 22 LTS recommendation before offering a runtime update.
- Require explicit confirmation for manual runtime installation or updates; report older candidates, unavailable repository metadata, and unsupported runtime branches.
- Block automatic downgrades before changing repositories, package locks, or packages, including calls from app and stack installers; remove the distro-sync downgrade and destructive package-removal retry.
- Deliver the shared runtime guard to existing installations through the normal source update, without changing the installed Node.js version or requiring a state migration.
- Add isolated regression checks for newer, equal, and older candidates, repeated downgrade attempts, missing installations, and repository lookup failures.
- Publish the release archive with SHA-256 and MD5 checksum assets through the existing GitHub Actions workflow.

## v1.3.105 — 2026-10-25 — Reconnect restored WordPress databases and confirm rollback cleanup

- Verify the managed WordPress database login before restoring and synchronize archived WordPress DB settings with the local VPS credentials, with atomic writes, private configuration backups, and PHP syntax validation.
- Serialize restores per domain, stop when rollback snapshots fail, validate database payloads before replacing files, and restore previous website files after database import or configuration failures.
- Ask whether to delete the rollback snapshot only after a successful restore; default to retaining it on Enter or end of input.
- Repair previously restored WordPress sites through an automatic, retryable migration; skip working connections, external hosts, and other application stacks.
- Add isolated regression checks for four application stacks, migration retry/idempotence, database reconnection, rollback retention/deletion, and failure handling.
- Verify a real WordPress full restore on the authorized VPS: file/database restore completed in 38 seconds, the rollback deletion prompt appeared, the snapshot was retained, and origin/public HTTPS returned HTTP 200.
- Publish the release archive with SHA-256 and MD5 checksum assets through the existing GitHub Actions workflow.

## v1.3.104 — 2026-10-25 — Add report-only YARA malware scanning

- Add Security Center option 21 to install/check YARA, scan a selected registered domain or all domains, configure daily/weekly scheduled scans, and review the latest JSON report.
- Bundle conservative starter rules for selected PHP webshell patterns and the harmless EICAR marker. Scans never modify, delete, quarantine, execute, or upload website files.
- Bound file size, engine memory, per-file and overall time; skip symlinks and non-regular files; limit scheduled scans to low CPU/I/O priority and 25% CPU. Report skipped files, errors, matches, and incomplete scans distinctly.
- Store configuration under `/etc/shieldpress` and restricted reports under `/var/shieldpress/logs`; retain 30 reports. Optional Telegram summaries use existing Security Alert settings.
- Verify on the AlmaLinux 9.8 test VM: YARA 4.5.2, 9 regression tests, 15 registered domains / 27,626 files scanned in 126.90s at 17,932 KiB peak process RSS, timer execution, incomplete-on-error reporting, rule restoration, and healthy HTTP/services. Scheduled scanning is left disabled after testing.
- Publish the release archive with SHA-256 and MD5 checksum assets through the existing GitHub Actions workflow.

## v1.3.103 — 2026-10-25 — Improve backup progress and confirm remote uploads

- Show live archive input throughput and approximate ETA without requiring pv; refresh interactive progress on one line instead of printing periodic status messages.
- Calibrate future archive and packaging estimates from successful runs, include final packaging in the full backup estimate, and use fast compression for the restore-compatible final package.
- Use English backup progress messages and remove incomplete final archives when packaging fails.
- Ask after successful manual Full, Files, and Database backups before uploading to configured remote destinations; default to No on Enter or end of input. Scheduled backups retain their configured upload policy.
- Report failed or unverified full backup uploads separately from local backup success.
- Publish the release archive with SHA-256 and MD5 checksum assets through the existing GitHub Actions workflow.

## v1.3.102 — 2026-10-24 — Restore single-key dashboard actions

- Register dashboard quick actions immediately when users press a number or q; Enter is no longer required.
- Keep action 1 mapped to Admin Menu and action 2 mapped to Update.

## v1.3.101 — 2026-10-24 — Skip generated Node.js output during ownership repair

- Exclude Next.js build and release directories from recursive chown as well as chmod, preventing permission repair from walking multi-gigabyte generated output.
- Keep ownership repair for source files and handle node_modules separately.

## v1.3.100 — 2026-10-24 — Improve Node.js deploy feedback and cleanup

- Show elapsed time and learned estimates for long Node.js deploy steps.
- Skip generated Next.js output during permission mode changes and batch chmod calls.
- Remove accumulated Next.js deploy backups after the restarted app passes a local HTTP check; retain backups when deployment validation fails.
- Publish the release archive with SHA-256 and MD5 checksum assets through the existing GitHub Actions workflow.

## v1.3.99 — 2026-10-23 — Simplify bulk database backup setup and domain cleanup

- Use sensible defaults for local database backup retention and daily schedule,
  and let operators apply one schedule to all missing database backups.
- On full domain deletion, remove per-domain database backup schedules and scripts,
  prune the domain from shared database and file backup jobs, and stop if crontab
  cleanup fails.
- Repair orphaned backup schedules during migration, including legacy domain cron
  entries, while preserving jobs for active domains.

## v1.3.98 — 2026-10-22 — Fix Monitor service stdout startup failure

- Send Monitor service stdout and stderr to journald instead of opening its
  application log path before startup. The daemon already writes detailed logs
  itself; this avoids systemd `209/STDOUT` failures under SELinux.

## v1.3.97 — 2026-10-22 — Include repository instructions in release archive

- Include the root `AGENTS.md` file in the GitHub release source archive as well
  as tracking it on the repository's `main` branch.

## v1.3.96 — 2026-10-22 — Document release and regression test requirements

- Document version, changelog, checksum, pre-push test, automatic migration,
  English-only source, and supported-stack regression requirements in
  `AGENTS.md`.

## v1.3.95 — 2026-10-22 — Apply PHP security updates during migration handoff

- Run the PHP security updater from the newly installed migration script during
  automatic post-update migration. This covers upgrades launched by older
  updater processes that continue executing their pre-update code after the
  source switch.
- Report PHP update success or pending status in the migration output.

## v1.3.94 — 2026-10-22 — Report automatic PHP security updates clearly

- Log a distinct start and completion message for the PHP security update step
  during ShieldPress upgrades, making it clear whether PHP package updates ran
  and whether the security baseline was verified.

## v1.3.93 — 2026-10-22 — Preserve MySQL socket defaults in PHP source builds

- Copy the active `mysqli` and `pdo_mysql` socket defaults from the installed
  vendor PHP runtime. This lets locally built PHP connect to MariaDB when its
  socket is outside the source build's default `/tmp/mysql.sock` path.
- Compile future source builds with their own configuration directory instead
  of the Remi system configuration directory.
- Diagnose the KH CODEWP HTTP 500 regression and test the fix against its
  production WordPress and Laravel roots through an isolated PHP-FPM instance.

## v1.3.92 — 2026-10-21 — Preserve installed PHP extensions in source patching

- Retain existing vendor PHP extensions that are not built into PHP, such as
  Imagick, by loading their ABI-compatible module files from the installed
  PHP 8.4 branch. Verify every previously loaded extension before promotion.
- Confirm the source patch against the KH CODEWP AlmaLinux VPS profile before
  updating its ten managed sites.

## v1.3.91 — 2026-10-21 — PHP 8.4 emergency security patching

- Automatically apply the official PHP 8.4.27 source release when Remi does not
  provide a verified security fix. Promote PHP CLI, CGI, phpdbg, phpize,
  php-config and PHP-FPM together, retain original entrypoints, verify existing
  extensions, and roll back failed promotions. Refuse to downgrade newer PHP.
- Update supported Remi PHP branches to their CVE-2026-109618 and
  CVE-2026-109619 fixed versions when available. Audit each installed branch
  and report when its package repository has no verified fix.
- Fix PHP package update detection, branch-specific package locks, policy file
  parsing and upgrade lock handling.
- Verify PHP 8.4.27 on the AlmaLinux 9 test VPS: CLI, CGI and PHP-FPM; two OOM
  regressions; extension availability; Nginx; WordPress and Laravel HTTP checks.
  PHP-FPM served 8.4.27 and both test sites returned HTTP 200.

# ShieldPress VPS - Changelog

## v1.3.90 — 2026-10-20 — Update previews and optional temporary backups

- Display installed and available plugin versions in the numbered selector,
  including differences between websites. Preview core and selected
  plugin/theme versions before confirming updates.
- Allow tar's live-file-change warning only when it is the sole exit-1 warning
  and the resulting compressed archive passes integrity checks. Keep blocking
  updates on real backup errors or corrupt archives.
- Ask whether to back up before updating (default: yes); remove each temporary
  backup after a successful update and retain it after failed updates.
- Cover version previews, warning/error classification, corrupt archives,
  backup opt-out and successful-only cleanup with isolated regression tests.

## v1.3.89 — 2026-10-20 — WordPress batch updates and admin password reset

- Update core, plugins, themes, or all components for one website or all managed
  WordPress websites; choose all plugins or a numbered selection across sites.
- Skip sites missing selected plugins, keep failed sites from stopping the batch,
  and report accurate per-site results in the update log and final summary.
- Resolve/install verified WP-CLI, use each site's PHP and Unix account, and
  require full file/database backups before updating. Run database migrations
  after core upgrades, including multisite networks.
- Reset admin passwords through WordPress APIs when WP-CLI is absent, and
  distinguish failed account queries from websites with no administrators.
- Add isolated WordPress update/reset regression coverage. Release assets
  include the archive, SHA-256 checksum, and MD5 checksum.

## v1.3.88 — 2026-10-18 — Fix Meilisearch API key creation

- Include the required `expiresAt` field when creating Meilisearch 1.12 API
  keys; save and display the ten-year expiration with the domain credentials.
- Keep the previous key active until its replacement is created, and show the
  Meilisearch API response when creation fails.

## v1.3.87 — 2026-10-18 — Meilisearch menu polish and download diagnostics

- Match the Meilisearch submenu to the standard ShieldPress header and colored
  menu layout.
- Download updates to a temporary file before installation and show disk-space
  or permission guidance when the download or install cannot write its file.

## v1.3.86 — 2026-10-18 — Meilisearch domain keys and setup

- Rewrite the Meilisearch setup menu in concise English with install/update and
  per-domain key management actions.
- Create search-only keys scoped to a domain-specific index; save credentials
  in the domain config for retrieval or revocation.
- Preserve existing Meilisearch data during setup and explain how to connect an
  application using the saved host, index and key.

## v1.3.85 — 2026-10-18 — Wait for Nginx HTTP-01 reload

- Retry HTTP-01 preflight briefly after Nginx reload so old workers finishing a
  graceful shutdown cannot send the challenge request to the application.

## v1.3.84 — 2026-10-18 — Reliable SSL HTTP-01 validation

- Serve new Let's Encrypt/ZeroSSL website challenges directly from a persistent
  Nginx webroot, bypassing PHP/Node.js application routing and dotfile rules.
- Verify HTTP status and exact challenge content for every requested hostname
  before submitting issuance; report routing/network failures and roll back
  Nginx on failure. Keep the original backup if rollback itself fails.
- Preserve custom ACME locations by refusing automatic replacement. Existing
  certificate renewal flows and mail authentication remain as configured.

## v1.3.83 — 2026-10-18 — Laravel dependencies, disk mounts and update access

- Run Laravel Artisan with the domain PHP version and install Composer dependencies when `vendor/autoload.php` is missing.
- Show `/home` separately from `/` in dashboard and disk usage views when it is a separate filesystem.
- Force a fresh update check when the user selects update, add a direct update option to the admin menu and clarify network errors.
- Create the safe Admin Menu shortcut `1` in both `/usr/bin` and `/usr/local/bin` on install and update.
- GitHub release workflow publishes the package with MD5 and SHA-256 checksum assets.

## v1.3.82 — 2026-10-13 — Adaptive Node.js build limits

- Calculate RAM, free-swap, V8 heap and CPU budgets for small and large VPSes.
  Reserve 40% of physical RAM and 512 MB of free swap for existing services;
  use 90-minute timeouts below 3 GB RAM and 60 minutes on larger hosts.
- Disable early memory reclaim while retaining a hard cgroup memory cap.
  Reject Next.js builds with a combined budget below 1536 MB and report
  build failures with guidance for OOM, timeouts and external builds.
- Pipe build output before writing logs to avoid systemd file-descriptor
  failures under SELinux; preserve the original build exit status.
- Exclude generated Next.js output from Tailwind scanning for both candidate
  and legacy deployment paths. Document webpack worker and memory settings.
- Verified on the TEST.MD AlmaLinux VPS with SELinux enforcing: a real
  Next.js 16.3.6 build and HTTP 200, six simulated host resource profiles
  applied through real systemd services, exit-code 42 propagation and timeout
  cleanup. MariaDB remained running with the same PID and start time.
- Six local regression tests and repository smoke/shell syntax checks pass.
  Small host profiles do not guarantee that every application fits in memory.

## v1.3.81 — 2026-10-07 — Domain recreation and terminal menu access

- Restore the shell command `1` to open Admin Menu on fresh installs and
  upgrades. Clarify dashboard navigation and accept whitespace around menu
  selections. Restore executable permissions and SELinux contexts on upgrade.
- Remove MySQL registry entries after successful database deletion so a
  deleted domain can be created again. Stop deletion when MySQL fails and
  remove the domain home before cleaning up its Linux account.
- Install Node.js 22 LTS in line with the upgrade policy. Temporarily unlock
  Node.js packages, synchronize newer Current builds to the LTS repository,
  verify the installed major and restore the package lock.
- Accept both `y` and `Y` for core package updates and show cancellation.
- Verified on AlmaLinux with SELinux enforcing: shell menu access through `1`
  and `shieldpress`, domain recreation with HTTP 200, and Node.js 22.23.3
  with the new version lock applied.

## v1.3.80 — 2026-10-06 — Stable Node.js production builds

- Run production builds in a systemd cgroup with a soft memory threshold,
  a hard limit of 60% of physical RAM, at most 1 GB swap, one CPU and a
  30-minute timeout. Bound native worker threads and Node's heap, and stop
  all build children together when the service times out.
- Serialize deployments and builds to prevent overlapping dependency changes
  and release handoffs. Exclude Next.js candidate and rollback directories
  from Tailwind's automatic source scanning.
- Add regression checks for resource limits, build exit status and concurrent
  deployment exclusion. Verified the manager's build function on the 4 GB
  AlmaLinux VPS: completed in 3 minutes 50 seconds with a 2 GB memory peak,
  while the live website continued responding with HTTPS 200.

## v1.3.79 — 2026-10-05 — Keep recovery menu accessible

- Acquire the recovery lock only during each scan, releasing it when the
  scan finishes. The running daemon no longer prevents WordPress menu 10
  from opening, and a busy manual scan reports its status without exiting
  the menu.
- Reapply the service migration to restart existing daemons with this fix.
- Verified on the TEST.MD AlmaLinux VPS with SELinux enforcing: installation,
  menu access while scanning, status, logs, stop/reinstall, and scan completion.

## v1.3.78 — 2026-10-05 — WordPress recovery daemon startup

- Send daemon stdout/stderr to journald to avoid systemd startup failure
  `209/STDOUT` when opening the recovery log is denied. Recovery events
  continue to use the script's persistent log.
- Align both installers to launch the recovery script through Bash.
- Automatically repair existing recovery services during updates, restarting
  enabled or running services. Failed migrations remain pending for retry.

## v1.3.77 — 2026-10-01 — SSL install and automatic renewal

- Detect and enable the actual Certbot timer (including AlmaLinux/RHEL
  `certbot-renew.timer`), verify activation, and create a persistent twice-daily
  fallback timer when no packaged timer exists. Report setup errors.
- Install SSL reuses existing Certbot lineages, preserves their provider and
  SANs, renews when due, and reinstalls HTTPS without deleting certificates.
  Failed issuance/installation restores the previous website configuration.
- Mail SSL uses Nginx HTTP-01 without stopping websites. Legacy standalone
  lineages migrate through Certbot reconfigure (2.3+), which validates the new
  method against staging before saving it. Deploy hooks reload Nginx and mail
  services consuming the renewed certificate.
- Existing installations receive an idempotent migration patch on update;
  failed migrations remain pending. Manual DNS certificates without an auth
  hook are explicitly identified as unable to auto-renew.
- SSL status recognizes all supported timers and reports a failed last job.
  Added isolated regression tests for scheduling, renewal, rollback and hooks.

## v1.3.76 — 2026-09-30 — Repair SSL configs without SSL metadata

- SSL cleanup no longer exits when a domain has no `SSL_TYPE` in
  `domain.env`. It now repairs stale or unterminated Certbot Nginx redirect
  blocks while preserving certificate files, allowing Cloudflare SSL setup on
  domains whose SSL metadata was never recorded.

## v1.3.75 — 2026-09-30 — SSL renewal and Cloudflare proxy support

- Fixed Certbot cleanup deleting Nginx closing braces and leaving malformed
  Cloudflare redirect blocks during SSL changes. Cleanup now removes the
  generated redirect lines safely, including already damaged blocks.
- Cloudflare Origin and custom certificate installs preserve the new cert/key
  while cleaning old SSL state, attach HTTPS to the website server block, and
  remove obsolete certificate files only after Nginx validates and reloads.
- Let's Encrypt and ZeroSSL installers support Cloudflare's orange-cloud proxy
  with HTTP-01 when port 80 reaches the origin. DNS edge IPs now produce a
  warning instead of being treated as a hard mismatch.
- SSL renewal now respects the provider: Certbot handles Let's Encrypt and
  ZeroSSL; Cloudflare Origin and custom certificates show provider-specific
  renewal guidance. Forced ACME renewal requires confirmation, and the
  Certbot call is bounded by the shared timeout.

## v1.3.74 — 2026-09-28 — Show remote backup transfer progress

- Manual PostgreSQL backups now display rclone transfer statistics and remote
  verification status while also writing them to the persistent remote log.
- A failed remote upload now reports where to find its details and confirms
  that the local backup is retained.
- Manual PostgreSQL and MariaDB backups now ask whether to upload to all
  configured remotes; choosing no saves the backup locally only.

## v1.3.73 — 2026-09-28 — Reliable database backups

- PostgreSQL backup jobs now include `/usr/sbin` in their cron PATH, allowing
  `runuser` to execute. A migration repairs existing individual and batch jobs
  retained in persistent config directories during updates.
- Remote retention now verifies an uploaded file and prunes only older backups
  with the same database name and timestamp format. It keeps the local copy if
  remote verification fails, avoiding loss when a destination contains files
  from another database.
- Individual database jobs now retain local archives per database and record
  upload failures separately. Batch jobs capture dump errors in the backup log.
- Manual MariaDB and PostgreSQL backups show ongoing progress or periodic
  status, and the All Databases screen distinguishes a configured schedule
  from an existing local backup file.
- Release assets include the archive plus SHA-256 and MD5 checksums.

## v1.3.72 — 2026-09-27 — Detect standalone DB backup schedules

- Fixed the All Databases list checking legacy standalone script names after
  current schedules started including the database engine in their filenames.
  Existing MySQL and PostgreSQL schedules now display as configured.

## v1.3.71 — 2026-09-27 — Configure all database backups separately

- Added an **All Databases** setup option that lists MariaDB and PostgreSQL
  databases, shows which already have active automatic schedules, and offers
  to configure each database without a schedule.
- Each database keeps its own generated backup script and cron schedule;
  standalone database script names include the engine to avoid MySQL and
  PostgreSQL name collisions.
- Standalone MariaDB backups now use the local socket when no password is
  configured, matching root socket authentication on common VPS installs.

## v1.3.70 — 2026-09-27 — Independent automatic backup schedules

- Replaced the combined automatic database batch entry with per-database
  scheduling for MariaDB and PostgreSQL, including databases linked to a
  domain and standalone databases.
- Added schedule status to database and domain selection lists. Database,
  files-only and full website backup lists show `AUTO Backup conf` when their
  schedule is active, or `No Backup` when no schedule is configured.
- Full website backups continue to include the domain database when available
  and the website files, with an independent schedule for each domain.

## v1.3.69 — 2026-09-25 — Backup scope and Node.js port checks

- Fixed scheduled database and file backups uploading without their domain
  scope. Backups now go under a distinct domain/type directory on remote
  storage; standalone database backups use a separate directory per database,
  so retention cannot remove another database's backup.
- Remote uploads now stop with a clear warning when no destination scope is
  provided instead of uploading into an ambiguous shared directory.
- Fixed Node.js domain creation assigning a port already configured for a
  stopped domain. Explicitly entered ports are also checked for range,
  listeners and existing domain assignments.
- Verified remote file backups for WordPress, Node.js, Next.js and PHP on the
  ShieldPress test VPS. Laravel was not present for a live backup test.

## v1.3.68 — 2026-09-24 — Isolated Next.js candidate builds

- Next.js apps whose config maps `NEXT_DIST_DIR` to `distDir` now build into a
  separate candidate directory, leaving the active output untouched during
  compilation. The manager verifies `BUILD_ID`, swaps to `.next-release`, and
  reloads PM2 with the matching runtime environment.
- The preceding release is retained for manual rollback. Apps without this
  config continue using the existing `.next` build and restore flow.
- PM2 uses `reload` for Next.js apps; zero downtime depends on cluster mode,
  while fork mode may fall back to a restart.
- Verified two consecutive Deploy / Build runs on AlmaLinux 9.8 with Next.js
  16.3.6; candidate output, PM2 runtime environment, retained rollback build
  and HTTP responses through Nginx were confirmed.

## v1.3.67 — 2026-09-23 — Legacy PM2 app-name migration

- Fixed Node.js Start, Restart and Deploy / Build rejecting a healthy
  per-domain PM2 process when an older setup named it after the display domain
  (for example, `example.com`) instead of its safe domain-user name
  (`example_com`).
- The manager now verifies the legacy app belongs to the selected domain by
  PM2 user and project root, renames it to the canonical name, preserves the
  configured port/environment, and saves PM2 before checking port ownership.
- Unrelated processes and apps in another domain's PM2 daemon remain rejected
  and are never adopted or stopped automatically.

## v1.3.66 — 2026-09-23 — Reliable Next.js PM2 launcher migration

- Fixed Node.js domains created before source upload retaining ShieldPress's
  temporary `app.js` PM2 process after a Next.js project is deployed.
- Start, Restart and Deploy / Build now detect that legacy launcher and replace
  it with the Next.js launcher under the domain user, configured port and
  project working directory.
- Stored the selected PM2 launch mode so future restarts preserve the intended
  application command while generic Node.js apps continue to use their
  configured entry or `npm start`.
- Added smoke-test coverage and verified the full Node.js Manager → Deploy /
  Build flow with a production Next.js 16.3.6 build on AlmaLinux 9.8, including
  PM2 persistence and Nginx proxy health checks.

## v1.3.65 — 2026-09-23 — MariaDB backup and database export fixes

- Fixed MariaDB Backup Database authentication when `root` uses Unix socket
  authentication by omitting an empty `password=` setting from temporary
  client configuration files.
- Added automatic fallback between `mariadb-dump` and `mysqldump`.
- Export Database now accepts the displayed database number as well as the
  database name and shares the same dump implementation as Backup Database.
- Fixed empty databases being displayed as `NULL MB`; they now show `0 MB`.
- Verified Backup Database and numeric Export on the AlmaLinux 9.8 VPS test
  host, including gzip and SQL output validation.

## v1.3.64 — 2026-09-22 — Reliable per-user PM2 systemd startup

- Node.js Manager now replaces PM2's stock `Type=forking`/PID-file systemd
  setup with foreground `pm2 resurrect --no-daemon` supervision. This avoids
  SELinux and systemd PID-file access failures for PM2 homes below
  `/home/domains`.
- Start, deploy, port-change and entry-change flows now enable and verify the
  domain user's PM2 systemd service immediately, so a startup failure is
  reported during the operation rather than after the next VPS reboot.
- Added smoke-test coverage for the foreground PM2 systemd setup.

## v1.3.63 — 2026-09-22 — Reliable MariaDB installer setup

- Fixed a false installer failure after MariaDB is installed and enabled: the
  systemd resilience check no longer treats a valid service as missing when
  the installer runs with `pipefail` enabled.
- Installer banner now identifies the product as **ShieldPress VPS** and reads
  its displayed version from `version.txt` instead of showing a stale “Stack
  v5” label.

## v1.3.62 — 2026-09-21 — Low-memory 1 GB VPS installation profile

- Accepts VPS instances exposing at least 900 MB RAM, covering providers that
  reserve part of a nominal 1 GB plan.
- Creates a 1 GB swapfile when a low-memory host has no swap configured.
- Reduces MariaDB, Valkey, PHP-FPM and PHP OPcache limits for hosts below
  1.5 GB RAM to reduce installation-time and runtime OOM risk.

## v1.3.61 — 2026-09-21 — Support 1 GB VPS installations

- Lowered the documented minimum RAM requirement for ShieldPress VPS from
  2 GB to 1 GB, matching the installer's existing 1024 MB hardware check.
- Updated the installation guide and README so supported VPS sizing is
  consistent across the project.

## v1.3.60 — 2026-09-21 — Sequential batch backups for multi-site VPS hosts

- Replaced the Auto Backup Setup creation choices with **Auto Backup Full DB**
  and **Auto Backup File**, designed for VPS hosts with many websites.
- Auto Backup Full DB selects multiple MySQL/MariaDB and PostgreSQL databases,
  then dumps them sequentially with a non-overlapping lock, low CPU/IO
  priority, configurable delay and per-database retention. MySQL dumps include
  routines, triggers, events and binary-safe data; completed archives are gzip
  validated before they are retained or uploaded.
- Auto Backup File selects multiple domains and runs them sequentially using
  Smart application-aware backups (WordPress content/config, Laravel source,
  or Node.js source), recent files changed in the last 24 hours, or a full
  source archive with dependency/build-cache exclusions.
- Batch jobs now retain stable auto-backup logging after remote-upload helpers
  are loaded. Verified on the AlmaLinux 9.8 VPS test host with MySQL,
  PostgreSQL, WordPress, Laravel and Node.js archives, plus lock contention.

## v1.3.59 — 2026-09-21 — Detect Next.js during PM2 migration

- Root PM2 migration now detects Next.js from `package.json` instead of
  trusting a stale `app.js` entry inherited from an older deployment.
- Migrated Next.js apps now start through `npm start` under the domain user,
  preventing immediate `MODULE_NOT_FOUND` crashes and Nginx 502 responses.
- Added regression coverage for replacing stale Next.js PM2 entry scripts.

## v1.3.58 — 2026-09-21 — Safer interrupted Node.js builds

- Kept Node.js dependency installation and production builds under the domain
  user so root-owned `node_modules`, `esbuild` and `.next` files are not
  recreated during deploys.
- Ran the bounded Node.js build timeout in the foreground process group so
  Ctrl-C and timeout termination reach the npm/Next.js build more reliably and
  do not leave stale Next.js workers behind.
- Node.js Deploy / Build automatically migrates a matching legacy root PM2 app
  to the domain user before touching build artifacts, with health checks and
  rollback protection.
- Release workflow publishes the MD5 checksum asset alongside SHA-256.

## v1.3.57 — 2026-09-19 — Safer Node.js releases and PM2 ownership migration

- Node.js Manager now shows a PM2-style domain overview with the configured
  port, listening state, PM2 ID/status, restart count, PID, memory, runtime
  user and uptime. Legacy root PM2 entries are explicitly marked for migration.
- Start, Restart, Deploy, port changes and entry-file changes now detect the
  selected domain's legacy root PM2 app. After confirmation, Deploy migrates
  and health-checks that app under the domain user before continuing; an
  unrelated process holding the port is reported, never killed automatically.
- Port ownership checks now handle the normal `pm2 start npm -- start` process
  tree, where Node (rather than npm) owns the listening socket.
- Split Node.js Deploy / Build into Standard update, Initial deploy, and
  Dependencies + DB migration modes. Production Prisma deploys now use
  reviewed, committed `prisma/migrations` via `prisma migrate deploy`; the
  previous unversioned `prisma db push` flow was removed.
- Database migration modes require an explicit confirmation that the database
  backup exists and migration SQL has been reviewed. Missing migration files,
  migration failures or Prisma client-generation failures stop before PM2 is
  restarted.

## v1.3.56 — 2026-09-18 — Preserve PHP-FPM log paths during updates

- Fixed atomic source updates removing the `/opt/shieldpress/logs` compatibility
  symlink after switching to the new release directory.
- Recreate ShieldPress runtime directories and compatibility symlinks immediately
  after the atomic switch, before service health checks run.
- Prevented PHP-FPM startup failures with status 78 when existing pools still
  reference `/opt/shieldpress/logs/php-slow`.

## v1.3.55 — 2026-09-17 — Idempotent Node.js PM2 deploys

- Node.js Manager Start/Ensure App now restarts an existing domain PM2 process
  instead of deleting it and creating a new process entry.
- Node.js Deploy / Build keeps the existing PM2 process and ID while updating
  its environment, preventing duplicate root and domain-user process entries.
- Deploy now detects `scripts.build` directly from `package.json`, avoids false
  build detection, and only adds the Next.js webpack flag to a plain `next build`
  script.
- Verified the Start and Deploy flows on the AlmaLinux 9.8 VPS test host with
  the PM2 process remaining online and its ID unchanged.

## v1.3.54 — 2026-09-16 — Default confirmation for updates

- The main dashboard and `shieldpress update` flow now show `Update now?
  [Y/n]` and proceed when Enter is pressed without requiring `y`.
- Explicit `n`/`N` still cancels the update.

## v1.3.53 — 2026-09-16 — Faster idempotent SELinux migration

- SELinux migration patches now read file-context rules once and only add or
  modify rules when needed.
- Removed repeated `already defined, modifying instead` warnings for existing
  domain paths such as `wp-content`, `storage` and `bootstrap/cache`.
- Reduced update time on VPS hosts with many websites by avoiding redundant
  `semanage` operations; patch state is now stored outside the replaceable
  `/opt/shieldpress` source tree so completed migrations are not rerun.

## v1.3.52 — 2026-09-16 — Safe PM2 ownership during Node.js deploys

- Node.js deploys now detect and replace a PM2 daemon for the selected domain
  that was previously created by `root`.
- Prevented root-owned Next.js processes from writing `.next` artifacts and
  causing `EACCES` build failures for the domain user.
- Applied the same PM2 ownership guard to first-time Node.js domain setup and
  verified the repaired flow on the AlmaLinux 9.8 VPS test host.

## v1.3.51 — 2026-09-16 — Direct database actions on replicas

- PostgreSQL Manager database selection now reads directly from `pg_database`
  for View, Backup and Auto Backup, including untracked physical-replica DBs.
- View Database Info now shows database size, owner, encoding, collation,
  connection limit, server version, data directory and recovery mode.
- PostgreSQL plaintext passwords are never inferred from the server; local
  metadata passwords are shown only when available.
- Destructive or write-oriented actions still require local ShieldPress metadata
  and should be performed on the Primary.

## v1.3.50 — 2026-09-16 — Direct PostgreSQL database listing

- PostgreSQL Manager → Database List now reads directly from `pg_database`.
- Standby servers now show replicated databases even when local ShieldPress
  metadata files were not copied with the PostgreSQL data directory.
- Locally tracked databases still show their configured user and creation time;
  untracked databases are clearly marked read-only in the list.

## v1.3.49 — 2026-09-16 — Persistent Standby replication password

- Standby setup now keeps a protected replication password file inside the
  new data directory and updates `primary_conninfo` to use it.
- Fixed Standby recovery repeatedly failing with `fe_sendauth: no password
  supplied` after the temporary `pg_basebackup` password file was removed.

## v1.3.48 — 2026-09-16 — Standby data directory permissions

- Standby initialization now sets the new PostgreSQL data directory to mode
  `0700` before `pg_basebackup`, preventing PostgreSQL startup failures caused
  by an insecure `0755` directory mode.

## v1.3.47 — 2026-09-16 — Confirm replication password

- Replication role passwords are now entered twice during both Primary and
  Standby setup, with an immediate mismatch check.
- Fixed replication role SQL to use safely escaped SQL literals instead of
  unsupported psql variable syntax.
- Verified create and update paths on the AlmaLinux 9.8 VPS test host,
  including a password containing special characters.

## v1.3.46 — 2026-09-16 — PostgreSQL replication role setup

- Fixed Primary setup failing with a PostgreSQL syntax error while creating or
  updating the replication role.
- Role creation and password updates now use explicit `CREATE ROLE`/
  `ALTER ROLE` paths instead of psql variables inside a dollar-quoted block.

## v1.3.45 — 2026-09-16 — Separate optional pgBackRest S3 setup

- PostgreSQL Primary setup no longer requires S3 credentials; streaming
  replication can now be configured independently.
- Added a separate `Configure pgBackRest S3` menu action and
  `--configure-s3` command for optional off-site WAL/PITR configuration.

## v1.3.44 — 2026-09-16 — PostgreSQL standby setup warning

- Fixed the PostgreSQL streaming replication wizard warning caused by
  `runuser -u postgres` inheriting an inaccessible `/root` working directory.
- Primary and Standby setup now switch to `/tmp` before PostgreSQL commands,
  keeping the setup output clean and making real `pg_basebackup` errors visible.
- Release workflow continues to publish both SHA-256 and MD5 checksums for the
  release archive.

## v1.3.43 — 2026-09-15 — Reliable Next.js production builds

- Next.js builds now use Webpack on Node.js deployments for predictable
  production compilation on small VPSes.
- Added a 15-minute build timeout with graceful termination and a 30-second
  forced cleanup window.
- Stale `.next/lock` files are removed only when no live Next.js build is
  detected, preventing repeated `Another next build process is already
  running` failures after interrupted deploys.
- Full deploy and first-time Node.js domain setup use the same protected build
  flow while preserving rollback to the previous `.next` output on failure.

## v1.3.42 — 2026-09-15 — Node.js build permission reliability

- Node.js Deploy / Build now runs npm, Prisma and Next.js with the configured
  `SYSTEM_USER` instead of using the PM2 process name as a Linux user.
- Fresh `.next` output directories are created and recursively assigned to the
  website user before Turbopack builds, preventing stale root-owned routes and
  `.next/trace` files from causing `EACCES` failures.
- PM2 build environments now set `HOME`, `USER` and `LOGNAME` consistently for
  the website user, while release updates continue to publish SHA-256 and MD5
  checksum assets.

## v1.3.41 — 2026-09-14 — WordPress recovery and cache health checks

- Recovery probes now bypass FastCGI cache, so cached 200/500 responses cannot
  hide a broken WordPress request.
- Recent PHP fatal and memory exhaustion errors now trigger a cooldown-protected
  PHP-FPM restart after service/socket diagnostics.
- Incomplete Wordfence updates are detected and the broken plugin is safely
  deactivated so the site can recover without deleting its files.
- Generated and repaired PHP-FPM pools allow access to their own Nginx cache
  directory, preventing false `open_basedir` warnings during cache purges.

## v1.3.39 — 2026-09-12 — Next.js deployment and cache reliability

- Failed Next.js builds now restore the previous `.next` build instead of
  leaving the running application without a production build.
- Node.js Nginx configuration prevents caching HTML while allowing immutable
  caching for `/_next/static/*` assets.
- Added regression checks for Node.js deploy rollback, Nginx cache policy and
  release package contents.
- Release generation now publishes both SHA-256 and MD5 checksum files.

## v1.3.38 — 2026-09-10 — Node.js and SSL deployment reliability

- Fixed Node.js deploys failing with `EACCES` when `/home/domains/<domain>/.npm`
  was left owned by root after an older deployment.
- Full deploys now use `npm ci` when a lockfile is present and rebuild stale or
  incomplete `node_modules` before installing dependencies.
- SSL issuance now validates every requested hostname, warns about IPv6 DNS,
  and stops Certbot after a bounded timeout instead of appearing hung forever.
- Release artifacts include both SHA-256 and MD5 checksums; SHA-256 remains the
  authoritative integrity check.

## v1.3.37 — 2026-09-09 — Database users, permissions and connection tests

- Added creation of separate MariaDB and PostgreSQL users for existing
  databases with selectable read, view, edit and delete permissions.
- Added database network configuration for bind address, port and restricted
  firewalld source rules; remote binding requires an explicit IP/CIDR.
- Added real TCP connection testing that selects a database and login account,
  authenticates and runs `SELECT 1`; the port configuration flow can run it
  immediately after opening a port.
- Updated the release/update documentation and retained SHA-256 as the
  authoritative checksum with MD5 generated as a compatibility asset.

## v1.3.36 — 2026-09-08 — Make WordPress recovery single-flight

- Prevented concurrent manual and daemon recovery scans from issuing
  overlapping PHP-FPM restarts.
- Made recovery and cooldown directories self-healing with safe permissions.
- Made cooldown marker writes atomic to avoid missing or partially written
  markers during recovery.

## v1.3.35 — 2026-09-07 — Make release checksum verification resilient

- Fixed updates aborting when GitHub release assets were still propagating and
  the SHA256 asset was temporarily unavailable.
- The updater now retries checksum downloads, prefers SHA256 and falls back to
  the published MD5 asset before refusing an unverified package.

## v1.3.34 — 2026-09-07 — Run Node.js build and PM2 under the domain user

- Fixed Node.js dependency installation and production builds running as root
  during deploy; `npm install`, Prisma commands and `npm run build` now run as
  the domain account.
- Fixed first-time Node.js setup starting PM2 before ownership, build and
  SELinux setup complete. PM2 now starts only after the final permission pass.
- Fixed PM2 falling back to `/root/.pm2` by explicitly setting the domain
  account's `HOME` and `PM2_HOME`, and initializing `module_conf.json` with the
  correct owner.
- Added post-build ownership repair so generated files remain owned by the
  domain account before the app is started or restarted.
- Verified the flow on AlmaLinux 9.8 with a real user-owned build, PM2 process,
  HTTP response and PM2 file ownership check.

## v1.3.33 — 2026-09-07 — Safe migration from root PM2 to per-domain users

- Added Node.js Manager option 14 to migrate a selected root PM2 application to
  its dedicated domain user with a brief, controlled restart.
- Preserves the PM2 script, arguments, environment and restart settings while
  moving application ownership to the domain account.
- Verifies the target process UID, HTTP listener ownership, stable health and
  systemd startup persistence before removing the root PM2 process.
- Automatically rolls back the app, ownership and startup configuration when
  migration fails; recovery data and command logs are saved under
  `/var/shieldpress/data/pm2-migrations/`.
- Rejects cluster/watch apps, mismatched working directories, unsafe external
  symlinks and hardlinks before stopping the running application.
- Added PM2 migration regression tests and live AlmaLinux verification for
  direct Node apps, `npm start`, service restart, rollback and concurrency.
- See `tests/PM2-MIGRATION-QA.md` for usage, preconditions and test scope.

## v1.3.32 — 2026-09-07 — Preserve backup settings and repair PostgreSQL scheduled backups

- Fixed updates nesting runtime configuration under `config/config`, making
  Remote Backup settings appear unconfigured. Updates now preserve directory
  contents and recover nested settings without overwriting active values.
- Added an automatic migration to recover nested settings even when the upgrade
  is launched by an older updater.
- PostgreSQL Manager manual and scheduled backups now use a packaged runner, so
  existing cron jobs receive fixes on update instead of depending on a generated
  script that disappears when the runtime directory is replaced.
- Failed PostgreSQL dumps now remove temporary output and never publish partial
  `.sql.gz` backups. Added gzip validation, a per-database lock, restrictive file
  permissions, and a predictable PATH for cron.
- PostgreSQL backup errors are recorded in
  `/var/shieldpress/logs/postgresql-backup.log`, including when cron redirects
  output to `/dev/null`.
- New schedules pass retention per job; manual backups no longer rewrite the
  shared runner or change scheduled retention. Updated updaters preserve the
  legacy runner's retention value for existing schedules.
- Fixed executable permissions for the PostgreSQL backup runner on installation
  and update.
- Verified on AlmaLinux 9.8 with actual cron execution, a 100,000-row backup and
  restore checksum comparison, failure/locking/retention tests, and repeated
  update configuration recovery tests. See `tests/BACKUP-QA.md` for scope.

## v1.3.31 — 2026-09-06 — SELinux hardening, crash resilience and dozens of reliability fixes

- Fixed adding a domain, or a domain requesting a new PHP version, leaving
  `/home/domains/<domain>` and the shared PHP slow-log directory without a
  proper SELinux file context; on SELinux-enforcing servers this made
  nginx/PHP-FPM start failing for that PHP version, taking down every other
  domain on the same version. Existing domains are retrofitted automatically
  during this update.
- Fixed PHP-FPM `pm.max_children` being sized independently per domain
  (`RAM/50`) with no regard for how many other domains already exist on the
  server, which could overcommit RAM by several times on a server with more
  than a few domains and trigger the kernel OOM-killer to kill MariaDB,
  PostgreSQL or PHP-FPM. Sizing now accounts for the number of domains on the
  server; existing domains are resized during this update.
- Added automatic recovery for MariaDB, PostgreSQL and PHP-FPM: they now
  restart automatically within seconds if killed (e.g. by the OOM-killer),
  instead of staying down until an admin notices and restarts them by hand.
- Fixed the "Enable Security Headers" Nginx feature having no effect on any
  domain, because the headers were added at the `http{}` level while every
  domain already sets its own `add_header` directives, which silently
  discards inherited ones in Nginx.
- Fixed Node.js apps running under a single shared root PM2 daemon instead of
  their own domain user, meaning a compromise of any Node.js app gave root
  access to the whole server; each domain now runs its own PM2 process under
  its own user.
- Fixed Clone Domain wiping the destination domain's files and database with
  no backup and no way to recover if the clone failed partway through; it now
  backs up the destination first and restores it correctly on failure.
- Fixed Clone Domain and WordPress Staging "Full Deploy" flushing the Valkey
  cache for the entire server instead of just the affected domain.
- Fixed Emergency Restore and System Integrity Check computing domain nginx
  filenames differently from how they are actually created, causing them to
  recreate a duplicate, conflicting vhost (dropping security headers and
  IPv6) for domains that already had a perfectly working config.
- Fixed closing a firewall port with no check for whether it is the port SSH
  is currently running on, which could lock out the admin with no warning.
- Fixed missing log rotation for ShieldPress's own logs (`domain.log`,
  `backup.log`, etc.), which grew unbounded over time.
- Fixed Email Server installation aborting silently partway through (Postfix/
  Dovecot/Rspamd never started, no clear error shown) when `bind-utils` was
  missing or when DNS for the mail hostname wasn't resolvable yet.
- Fixed SSL renewal for mail and webmail reporting success and reusing an
  expired certificate when `certbot` actually failed, because its exit code
  was being read from `tee` instead of `certbot` itself.
- Fixed several backup/restore/upgrade paths that could report success on a
  failed `mysqldump`/`pg_dump`/`gzip` step because the exit code was read
  from the wrong stage of a pipeline (upgrade pre-flight DB dump, DB import,
  PostgreSQL migration restore).
- Fixed the Upgrade Manager's MariaDB upgrade reporting success even when the
  package upgrade itself failed, and closed a gap where "Update Core
  Packages" could bump Nginx/MariaDB/PostgreSQL/PHP/Node.js outside of the
  Upgrade Manager's backup and rollback safety net.
- Long-running interactive backup/restore operations (archiving, DB dump/
  import, extraction) now show periodic progress instead of appearing to
  hang when `pv` isn't installed.
- Updating ShieldPress now reloads straight into the new version on success
  instead of asking you to exit and relaunch it manually.
- Confirmation prompts across the whole product were reviewed: safe,
  reversible actions (backups, enabling a feature, reloading a service) can
  now be confirmed with just Enter, while destructive actions (delete,
  overwrite, DROP, uninstall, SSH/firewall changes) still require an explicit
  answer.
- Fixed WordPress Auto-Recovery only detecting HTTP 500-504 responses, so a
  broken page that WordPress itself renders with a 200 status (critical
  error notice, lost database connection, a fatal PHP error) was never
  detected or auto-fixed, leaving a stale cached error page live until an
  admin logged in and cleared the cache by hand; it now also scans page
  content for these common WordPress error messages.
- Numerous smaller fixes: SFTP account deletion not locking the OS password,
  firewall CIDR rules that could match and block the admin's own IP, RAM
  swap creation not checking free disk space first, and others.

## v1.3.30 — 2026-09-06 — Backup, cron and Nginx auth reliability fixes

- Fixed Laravel PostgreSQL Manager backups being reported as successful when
  `pg_dump` failed, silently leaving an empty or truncated `.sql.gz` file;
  the backup script now detects the failure and removes the bad file instead.
- Fixed the Laravel PostgreSQL Manager backup directory ignoring a custom
  `BACKUP_GLOBAL_DIR`, which could make backups land in a different path than
  where they are listed from.
- Fixed changing a Laravel PostgreSQL database password failing (or silently
  desyncing the stored password from the real one) when the password
  contained a single quote or other SQL-sensitive characters.
- Fixed WordPress Quick Harden and WP-Cron Manager installing a malformed
  system cron entry that never actually ran `wp-cron.php`, leaving scheduled
  posts, plugin cron tasks and other scheduled events silently stopped after
  hardening; the generated cron job now runs correctly as the domain's own
  system user instead of failing (or running as root).
- Fixed WordPress Staging "Full Deploy (Staging → Live)" rollback restoring
  only the database and not the live files when a deploy failed partway
  through a file sync.
- Fixed WordPress Staging DB sync commands reporting success even when the
  underlying import failed; a failed live DB sync is now automatically
  restored from its pre-sync backup.
- Fixed the WordPress Auto-Recovery daemon flushing Redis, Memcached and the
  Nginx cache for the entire server when only one domain was unhealthy; cache
  clearing is now scoped to the affected domain.
- Fixed Nginx URL Password Protection inserting the auth block into the wrong
  server block on SSL-enabled domains (the HTTP-to-HTTPS redirect block
  instead of the real HTTPS server block), leaving the intended URL
  unprotected while reporting success.
- Fixed Nginx URL Password Protection generating an invalid config (nested
  `location` inside an exact-match `location`) when protecting a file-like
  URL such as `/wp-login.php`, which made protecting the most common
  WordPress login/admin files impossible.
- Fixed the auto cache-purge mu-plugin trusting the client-supplied `Host`
  header to pick which domain's cache to purge; it now uses the site's
  configured home URL, closing a cross-domain cache-purge spoofing path on
  shared hosts.
- Fixed the cache warmup script prompting for cron setup input and waiting on
  a keypress even when run unattended via its own `--auto` cron job, which
  could hang the process.

## v1.3.29 — 2026-09-05 — Remote backup and PostgreSQL auto-backup controls

- Added enable, disable and schedule-list controls to PostgreSQL Manager Auto Backup.
- Connected PostgreSQL Manager backups to the shared Remote Backup configuration.
- Added manual upload of existing domain and PostgreSQL backups from Remote Backup Settings.
- Added upload timing, bounded timeouts and retries to remote backup transfers.
- Release assets now include an MD5 checksum alongside the SHA-256 checksum.

## v1.3.28 — 2026-09-04 — PostgreSQL replication and safer operations

- Improved the PostgreSQL backup pipeline with strict error handling and empty
  dump detection so failed or incomplete backups are not reported as valid.
- Reworked Streaming Replication setup with clearly separated Primary and
  Standby roles, active-cluster detection, safer confirmation prompts and a
  rollback path when Standby initialization fails.
- Removed the duplicate PostgreSQL Manager menu entry and improved fast menu
  input handling in the dashboard.
- Added sensible defaults to common Laravel, WordPress, Node.js, database and
  backup prompts while retaining explicit confirmation for destructive actions.
- Updated Roundcube installation detection to follow the current upstream
  release and added installed webmail version reporting.
- Verified shell syntax and PostgreSQL backup/replication menu smoke tests on
  AlmaLinux 9.8.
- Release artifacts include a SHA-256 checksum; installers and updaters refuse
  unverified or mismatched packages.

## v1.3.27 — 2026-09-03 — Laravel Supervisor queue workers

- Added `Laravel Manager → Supervisor Manager` as menu option 6.
- Added Supervisor installation and service checks for DNF and APT systems.
- Added per-domain Laravel queue worker configuration using `supervisorctl`.
- Added worker status, start, stop, restart, log viewing and removal actions.
- Added automatic Supervisor configuration reload and queue worker autostart.
- Tested Laravel 13 domain creation, Composer/npm build, production deployment,
  Artisan commands, permissions, scheduler and Supervisor worker lifecycle on
  AlmaLinux 9.8.

## v1.3.26 — 2026-09-02 — Complete user guide
- Added `GUIDE.md`, a full English operational guide covering installation,
  application managers, backups, remote storage, PostgreSQL WAL, streaming
  replication, failover, security, monitoring and troubleshooting.

## v1.3.21 — 2026-09-01 — PostgreSQL WAL retention

- Added a daily per-cluster systemd timer for `pgBackRest expire` with a retention target of 7 full pgBackRest backups.
- Added retention logs outside the runtime source tree.
- Preserved existing ShieldPress daily backups; WAL expiry only operates on the pgBackRest repository and backup chain.

## v1.3.20 — 2026-09-01 — Update backup retention fix

- Stored updater rollback archives outside `/opt/shieldpress` so a successful atomic source switch cannot delete the backup it just created.
- Documented the persistent update-backup location.

## v1.3.19 — 2026-09-01 — PostgreSQL WAL, secure updates and Node.js reliability

- Added PostgreSQL WAL policy configuration by selecting a database from a numbered list.
- Added shared-cluster WAL archive handling with pgBackRest, per-domain status files, logs, alerts and one-minute health polling without running `pg_dump` every minute.
- Added support for explicitly isolated PostgreSQL clusters with separate pgBackRest stanzas.
- Preserved the existing daily backup schedule and documented the shared-cluster model.
- Fixed PostgreSQL metadata quoting, SELinux context restoration and missing WAL registry handling.
- Fixed Next.js PM2 start/restart flows so the domain port is passed explicitly and environment changes are refreshed.
- Added checksum-gated ShieldPress installation and update packages.
- Added a CVE/dependency audit covering DNF security advisories, Composer, npm and WordPress checksums.
- Fixed installer behavior without a TTY, normalized installed source ownership/permissions and made Fail2ban start on fresh servers without domain logs.

## Unreleased — Source-Available Software License

- Replaced the ShieldPress VPS Proprietary License with the ShieldPress
  Source-Available Software License.
- Allowed viewing, security audit, personal and internal use, private
  modification, and contributions through Pull Requests.
- Continued to prohibit public redistribution, competing forks, rebranding,
  sale, sublicensing, and hosted or SaaS commercial use without a separate
  written license.
- Clarified that public source on GitHub does not transfer ownership and
  does not make ShieldPress Open Source software.

## v1.3.18 — 2026-08-29 — Node.js deployment modes and source backup

- Added build-only and full deployment modes to the Node.js Manager.
- Full deployment runs dependency installation and Prisma database commands;
  build-only deployment skips them and refreshes the PM2 environment.
- Added an optional pre-deploy source backup, enabled by default, excluding
  `uploads/`, `public/`, and `node_modules/`.

---

## v1.3.17 — 2026-08-25 — Composer runtime validation

- Validate the Composer phar with the managed PHP 8.4 binary before reporting the Laravel runtime as ready.
- Use the absolute Composer path and ensure `/usr/local/bin` is available in the runtime PATH.
- Prevent Laravel deployment from proceeding when Composer installation is incomplete.

---

## v1.3.16 — 2026-08-25 — Composer download fallback

- Download Composer directly from the official GitHub release when installing the Laravel runtime.
- Removed the fragile installer-signature path that reported a misleading mismatch when the installer file could not be downloaded.
- Added explicit outbound HTTPS guidance when the VPS cannot reach the Composer download endpoint.

---

## v1.3.15 — 2026-08-25 — Laravel deployment and Composer reliability

- Added Composer preflight checks to Laravel component installation and production deployment.
- Improved Composer installation with bounded IPv4 downloads, retries, timeout handling, and binary validation.
- Ensured Laravel/Vite builds install development dependencies so the local `vite` binary is available.
- Renamed the Laravel domain menu item to `Add / Install Laravel Domain` for clarity.
- Documented the Laravel domain setup and deployment behavior in the README.

---

## v1.3.14 — 2026-08-17 — Proprietary licensing and brand protection

- Changed new releases from GPLv3 to the ShieldPress VPS Proprietary License.
- Reserved all rights to the source code and prohibited unauthorized copying,
  modification, forking, redistribution, rebranding, resale, and derivative
  releases.
- Added `TRADEMARK.md` to protect the ShieldPress brand and official identity.
- Established vithanhlam as the sole author of the official project and
  prohibited AI author or co-author attribution.
- Clarified that previously distributed GPLv3 versions retain their existing
  GPLv3 rights and are not relicensed retroactively.

---

## v1.3.13 — 2026-08-17 — GitHub-powered installation and updates

- Added a GitHub-backed update source for version checks and source packages.
- Added support for installation through a custom-domain bootstrap script while downloading the source from GitHub.
- Added release asset, release tag, and `main` branch package fallbacks.
- Added optional SHA-256 verification for release packages.
- Updated the public project screenshot and release metadata.
- Kept all README and version information in English.

---

## v1.3.9 — 2026-08-17 — Public GPLv3 repository layout, GitHub update source

- Published repository under GPLv3 with `LICENSE`, `CONTRIBUTING.md`, and `SECURITY.md`.
- Reorganized source under `shieldpress/` for clearer install-from-git workflow.
- Added root `install.sh` and `tests/smoke.sh` for clone install and PR checks.
- About screen license label updated from Proprietary to GPLv3.

### Update source moved to GitHub (`core/update-source.sh`)

Version checks and update packages now come from the GitHub repository instead of a
private update server, so a domain only has to serve the bootstrap installer.

- New `core/update-source.sh` resolves the version URL, package candidates, checksum URL,
  and locates the source root inside an extracted archive.
- `modules/update/updater.sh` tries the release asset, then the tag tarball, then the
  branch tarball, verifying the published SHA-256 when a release checksum exists.
- `modules/update/update-menu.sh`, `shieldpress.sh`, and the login profile check the
  GitHub version file, with the newest release tag as fallback.
- Root `install.sh` works from a clone or piped through `curl`, and writes
  `/etc/shieldpress/update.conf` so the repo and branch can be overridden per server.

---

## v1.4.0 — 2026-08-06 — Email: SSL Fix on Reinstall, Webmail Reinstall Option, Optional HTTP Auth

### Email Server — Fix SSL on Reinstall (`modules/email/install-email.sh`)

**Problem:** Uninstalling and reinstalling the email server caused SSL to break for `mail.domain.com`. During reinstall, the installer always ran `certbot certonly --standalone` from scratch, which could fail if the certificate was not yet due for renewal or if there was a timing conflict with the existing Let's Encrypt cert.

**Fix:** The installer now checks whether a valid Let's Encrypt certificate already exists at `/etc/letsencrypt/live/mail.${MAIL_DOMAIN}/fullchain.pem` before calling certbot.

- If the certificate **exists and is valid** (not expired within 24h): reused directly — `smtpd_tls_cert_file` / `smtpd_tls_key_file` in Postfix and `ssl_cert` / `ssl_key` in Dovecot are updated without running certbot. Expiry date is shown.
- If the certificate **does not exist or is expired**: certbot runs as before (stops Nginx, standalone challenge, restarts Nginx).
- Error message updated to point to the new **[12] Install SSL** menu item instead of suggesting a full reinstall.

---

### Email Menu — New [12] Install SSL (mail) (`modules/email/email-menu.sh`, `modules/email/install-ssl-mail.sh`)

Added a dedicated **Install SSL (mail)** option as a standalone action, accessible any time without reinstalling the email server.

**New script `install-ssl-mail.sh`:**
- Shows current certificate status and expiry date (if cert exists)
- Option to force-renew even if cert is still valid
- Checks DNS: verifies `mail.domain.com` A record points to this server before running certbot
- Stops Nginx temporarily, runs `certbot certonly --standalone`, restarts Nginx
- On success: applies cert to Postfix + Dovecot and restarts both services
- On failure: shows diagnostic command

**Menu change:**
- `[12] Install SSL (mail)` — new
- `[13] Uninstall Email Server` — shifted from 12

---

### Webmail — Add Reinstall Option, Remove Redundant SMTP Fix (`modules/email/webmail-info.sh`)

**[4] option changed:**
- **Removed:** `[4] Fix SMTP config error (cannot send email)` — this fix is now handled automatically by the migration patch `SP_138_FIX_WEBMAIL_SMTP` (added in v1.3.8) which runs on update. The manual option is no longer needed.
- **Added:** `[4] Reinstall Webmail` — uninstalls Roundcube and immediately reinstalls it (calls `uninstall-webmail.sh` then `install-webmail.sh`). Asks for confirmation before proceeding.

---

### Webmail — HTTP Basic Auth Now Optional (`modules/email/install-webmail.sh`)

**Before:** Installation always required entering an HTTP Basic Auth username and password.

**After:** HTTP Auth setup is optional and context-aware:

- **If `.webmail_htpasswd` already exists** (set via Webmail settings → [1] Change HTTP Auth password, or from a previous install): prompts `Keep existing HTTP Auth? (Y/n)` — default Y. Existing credentials are preserved without re-entry.
- **Fresh install / no existing auth:** prompts `Set up HTTP Basic Auth? (y/N)` — default N. Skipping is the default; auth can be configured later from Webmail settings [1].
- The Nginx vhost now conditionally includes `auth_basic` / `auth_basic_user_file` only when a `.webmail_htpasswd` file is present — no Nginx errors when auth is skipped.
- Success screen adapts: shows auth username if configured, or a note to set it up later via settings [1].

---

## v1.3.9 — 2026-08-05 — Backup: Fix Unexpected Files on Google Drive After Upload

### Remote Backup Upload Fix (`modules/backup/_backup_helper.sh`, `modules/backup/remote-backup.sh`)

**Problem:** After backing up and uploading to Google Drive, an unexpected file with an unrecognized name appears in the remote storage.

**Root causes (two bugs):**

- **[Bug 1] `--create-empty-src-dirs` on single-file copy:** `rclone copy "$FILE" "$DEST" --create-empty-src-dirs` — this flag instructs rclone to replicate empty subdirectories from the source into the destination. When the source is a single file (not a directory), rclone may traverse the parent directory path and create placeholder entries on Google Drive, resulting in unexpected files/folders appearing alongside the actual backup. **Fix:** replaced with `--no-traverse` (tells rclone to skip the directory listing and upload the single file directly — faster and creates no side-effect entries).

- **[Bug 2] Test upload leaves `_test/` folder on Google Drive:** `test_remote()` used `rclone deletefile` to remove the test file after a successful test, but did **not** remove the `_test/` directory itself. The empty `_test/` folder (and the test file if `deletefile` failed silently) remained permanently in the remote. **Fix:** after deleting the test file, now also calls `rclone rmdir` to remove the empty `_test/` directory.

**Additional fix:** `prune_remote_backups()` now uses a named `mktemp` template (`/tmp/sp_prune_XXXXXX`) instead of anonymous `mktemp`, making temp files identifiable in `/tmp` if cleanup fails.

**Added:** file existence check in `remote_upload_backup()` — warns and skips upload if the backup file is not found instead of letting rclone error silently.

---

## v1.3.8 — 2026-08-05 — Webmail: Fix SMTP Config Error (Cannot Send Email)

### Roundcube SMTP Config Fix (`modules/email/install-webmail.sh`, `modules/email/webmail-info.sh`)

**Problem:** Roundcube shows "SMTP config error" when attempting to send email.

**Root causes (two separate bugs):**

- **[Bug 1] Duplicate port in `smtp_host`:** The config set `smtp_host = 'tls://localhost:587'` (port embedded in the host string) AND `smtp_port = 587` as a separate key. Roundcube/Net_SMTP parses the host string and tries to connect using the embedded port; having `smtp_port` set simultaneously causes a conflict that results in the SMTP config error.
- **[Bug 2] Missing `allow_self_signed`:** `smtp_conn_options` had `verify_peer => false` and `verify_peer_name => false` but was missing `allow_self_signed => true`. On some PHP/OpenSSL builds, the STARTTLS handshake with Postfix's self-signed certificate is still rejected even with `verify_peer = false` unless `allow_self_signed` is explicitly set.

**Fix — new installs (`install-webmail.sh`):**
- `smtp_host` changed to `tls://localhost` (no embedded port).
- `smtp_port = 587` kept as a dedicated key.
- Added `allow_self_signed => true` to both `smtp_conn_options` and `imap_conn_options`.
- Removed redundant `default_host` and `default_port` keys (superseded by `imap_host`).

**Fix — existing installs (`webmail-info.sh` → option [4] Fix SMTP config error):**
- New menu option that patches a running Roundcube config in-place without reinstalling.
- Rewrites `smtp_host` to `tls://localhost`, ensures `smtp_port = 587`, and injects `allow_self_signed => true` into both SMTP and IMAP conn_options.
- Removes leftover `default_host` / `default_port` entries if present.

---

## v1.3.7 — 2026-08-05 — Email: Amazon SES SMTP Credentials, Optional Password Confirm

### Amazon SES SMTP Credentials (`modules/email/install-email.sh`, `modules/email/setup-relay.sh`)

**Problem:** The SES relay setup prompted for "Access Key ID" and "Secret Access Key" (IAM terminology), which are **not** the correct credentials for SES SMTP. SES SMTP requires a separate set of credentials generated from *SES Console → SMTP Settings → Create SMTP Credentials*.

**Fix:**
- Renamed input labels from `SES Access Key ID / SES Secret Access Key` → `SES SMTP Username / SES SMTP Password` in both `install-email.sh` and `setup-relay.sh`.
- `SES SMTP Password` input is now hidden (`-sp` flag) to prevent the password from appearing on screen.
- Added a hint line pointing users to the correct location: *"Go to: SES Console → SMTP Settings → Create SMTP Credentials — SMTP Username and Password are separate from IAM credentials."*

---

### Optional Password Confirmation (`modules/email/install-email.sh`)

**Change:** During email server installation, the "Confirm password" step is now optional.

- After entering the password, a prompt `Confirm password? (y/N):` appears. Default is **N** (press Enter to skip).
- Choosing **N** accepts the password immediately without re-entry — faster for experienced users.
- Choosing **Y** requires typing the password a second time to confirm, identical to the previous behavior.

---

## v1.3.6 — 2026-08-03 — Security Hardening, MySQL/PHP Slow Log, SSL Fix, Auto-Guard

### Security Hardening (9 fixes)

**Files:** `core/helpers.sh`, `modules/security/security-menu.sh`, `modules/domain/helpers.sh`, `modules/isolation/isolation-menu.sh`, `modules/database/export-db.sh`, `modules/sftp/sftp-manager.sh`, `modules/wordpress/secure-wp.sh`, `modules/database/create-db.sh`

- **[C1]** `validate_ip()` — Validates each octet in the range 0–255 and CIDR prefix 0–32, instead of only checking the format pattern.
- **[C2]** `domain.env` + `config/` — Changed permissions to `root:root 700/600` so that the domain Linux user cannot read DB or SFTP passwords stored in `domain.env`. Applied automatically for new domains; existing domains are updated by running `Isolation → Repair All`.
- **[C3]** `export-db.sh` — `mysqldump` now uses `--defaults-extra-file` (temp file with mode 600) instead of passing `-p"$PASS"` on the command line, preventing password exposure via `ps aux`.
- **[H1]** `helpers.sh` — `mysql_defaults_file()` now applies `chmod 600` before writing credentials and uses `printf` instead of a heredoc, narrowing the race window between file creation and content write.
- **[H2]** PHP `open_basedir` — Removed the shared `/tmp` from `open_basedir` (which allowed cross-domain reads); replaced with the per-domain `$DOMAIN_PATH/tmp`. Applied to new domain creation and to `apply_open_basedir_all` in the isolation repair tool.
- **[H5]** `isolation-menu.sh` — `SYSTEM_USER` is now validated against `[a-zA-Z0-9_-]` before being passed to `chown`, preventing path traversal if `domain.env` is tampered with.
- **[H6]** Security menu — IP is now validated with `validate_ip()` before calling `fail2ban-client set sshd unbanip`.
- **[M1]** `log_ip_event()` — Strips `\n`, `\r`, and `|` from all user-controlled fields before writing to the IP history log, preventing log injection.
- **[M5/M6]** Increased entropy: WP salt fallback now uses `openssl rand -base64 48`; DB password length increased from 16 to 24 characters.

---

### MySQL Slow Query Log Viewer (`modules/monitor/monitor-menu.sh` — option 10)

Added **MySQL Slow Query Log Viewer** (Monitor menu → option 10):
- Checks whether `slow_query_log` is enabled in MariaDB/MySQL and offers to enable it if not (configurable `long_query_time`, persisted to `/etc/my.cnf.d/shieldpress-slow.cnf`).
- Analysis views: top 10 slowest queries (`mysqldumpslow -s t`), top 10 most frequent slow queries, summary stats (total count, average time, max time, top databases by slow query count).
- Option to disable slow query logging from the menu.

### PHP Slow Log Analyzer (`modules/monitor/monitor-menu.sh` — option 11)

Added **PHP Slow Log Analyzer** (Monitor menu → option 11):
- Select a domain to read its `$LOG_DIR_PHP_SLOW/{domain}-slow.log`.
- Views: top 10 slow scripts by frequency, summary stats (total entries, average and max execution time), last 30 raw log entries.

---

### SSL Fix — Multi-Provider Detection (`modules/ssl/check-ssl-status.sh`)

**Problem:** `check-ssl-status.sh` hardcoded the path `/etc/letsencrypt/live/$DOMAIN/fullchain.pem` for all SSL providers, causing ZeroSSL, Cloudflare Origin, and Custom certificates to show as `disabled` even when correctly installed.

**Fix:**
- Reads `SSL_TYPE` from `domain.env` and resolves the correct certificate path per provider:
  - `letsencrypt` / `zerossl` → `/etc/letsencrypt/live/$DOMAIN/fullchain.pem`
  - `cloudflare` → `/etc/nginx/ssl/{clean}/cloudflare-origin.pem`
  - `custom` → `/etc/nginx/ssl/{clean}/fullchain.pem`
- Auto-detects the certificate type for older domains that do not yet have `SSL_TYPE` set.
- Added a **Provider** column to the status table (Let's Encrypt / ZeroSSL / Cloudflare / Custom).
- Checks both `certbot.timer` and `acme.sh` cron for ZeroSSL auto-renew status.

---

### Auto-Guard — Automated Attacker Blocking (`modules/security/security-menu.sh` — option 18)

Added **Auto-Guard** (Security menu → option 18):
- Configurable thresholds for total requests, 4xx errors, and wp-login/xmlrpc hits over the last 10 minutes.
- Runs automatically on a **systemd timer** (default every 5 minutes, configurable).
- When any threshold is exceeded: triggers `auto_block_attackers`, writes to the auto-guard log, and sends a Telegram notification.
- Security dashboard compact now shows Auto-Guard status (ENABLED / off).
- Management menu: enable / reconfigure, disable, view log, run an immediate check.

---

## v1.3.1 — 2026-08-01 - Email Server: Webmail Session Fix, WordPress SMTP Guide & Cloudflare Warning

### Webmail Session Logout Fix (`modules/email/install-webmail.sh`, `modules/email/webmail-info.sh`)

**Problem:** Roundcube webmail logs users out unexpectedly, especially behind NAT, VPN, or mobile networks.

**Root cause:** `$config['ip_check'] = true` causes Roundcube to invalidate the session whenever the client IP changes mid-session. On shared NAT or networks where IP can rotate, this triggers a logout on nearly every page load.

**Fix — new installs:** `install-webmail.sh` now generates config with `ip_check = false` and `session_lifetime = 60` (was 30 minutes).

**Fix — existing installs:** `webmail-info.sh` now shows a session health indicator and a new option **[3] Fix session logout** that patches the running Roundcube config in-place (`/var/www/webmail/config/config.inc.php`) without reinstalling.

---

### WordPress SMTP Guide (`modules/email/client-guide.sh`)

Added **section 7 — WordPress SMTP** to the Client Setup Guide:
- Correct settings: Host = `mail.domain`, Port = `587`, Encryption = **TLS** (not SSL), Username = **full email address**
- Step-by-step instructions for WP Mail SMTP plugin
- Common mistakes table: SSL vs TLS, partial username vs full email
- Note on disabling SSL verification when using self-signed certificate

---

### WordPress SMTP Test (`modules/email/test-email.sh`)

Added **option [5] — Test WordPress SMTP** that simulates exactly how a WordPress SMTP plugin connects:
1. Checks port 587 is listening
2. Tests STARTTLS handshake
3. Runs SMTP AUTH PLAIN with the selected account credentials

On success: shows correct plugin settings side-by-side.
On failure: shows the specific cause (wrong password, account missing, SASL not connected to Postfix) with debug commands.

---

### Cloudflare Proxy Warning — Email Ports (`modules/email/dns-guide.sh`, `client-guide.sh`, `test-email.sh`)

**Problem confirmed:** When Cloudflare proxy (orange cloud) is enabled on the `mail` A record, ports 25, 587, and 993 are blocked. SMTP and IMAP connections from all clients (WordPress, Outlook, Thunderbird, mobile) fail even though the server itself is working correctly.

**Changes:**
- `dns-guide.sh` — A record entry now shows `Proxy: DNS only (grey cloud) — NEVER orange cloud` with a highlighted warning block explaining why
- `client-guide.sh` — Troubleshooting section now includes a dedicated **"Using Cloudflare?"** block with step-by-step instructions to set the `mail` record to grey cloud
- `test-email.sh` — WordPress SMTP test success message now includes Cloudflare as item #4 to check if WordPress still fails after server auth passes

---

## v1.3.0 — 2026-07-31 - SSL Overhaul, ZeroSSL, Cache & DB Import Improvements

### ZeroSSL Support (`modules/ssl/install-ssl-zerossl.sh`, `modules/ssl/ssl-menu.sh`)

Added ZeroSSL as a free SSL alternative to Let's Encrypt with less strict rate limits.

- Fully automatic — EAB credentials generated via ZeroSSL API, no manual registration needed
- Falls back to manual EAB input if API is unavailable
- Credentials saved to `config/zerossl-eab.env` for reuse
- Auto-renew via `certbot.timer` (certbot auto-detects ACME server per cert)
- Added progress message during ACME challenge ("This may take 1-2 minutes...")
- SSL menu updated: option 2 = ZeroSSL

### SSL Install Bug Fixes (`modules/ssl/install-ssl-cloudflare.sh`, `install-ssl.sh`, `install-ssl-custom.sh`)

**BUG — Duplicate SSL directives break Nginx (CRITICAL)**
- `sed` patterns like `/listen 80/a\...` matched both `listen 80;` and `listen [::]:80;`, inserting SSL directives twice → Nginx syntax error → rollback
- Fix: All `sed` append commands now use `0,/pattern/{/pattern/a\...}` to match only the first occurrence
- Also adds `listen [::]:443 ssl;` alongside `listen 443 ssl;` for proper IPv6 support

**BUG — Nginx errors hidden**
- `nginx -t 2>/dev/null` suppressed all error output → user sees "rolling back" with no explanation
- Fix: Captures error with `nginx -t 2>&1` and displays it before rollback

### SSL Type Switching (`modules/ssl/ssl-utils.sh`, `modules/ssl/remove-ssl.sh`)

Added `cleanup_old_ssl()` helper to safely switch between SSL types without conflicts.

- Called automatically by all 4 install scripts before installing new cert
- Removes old certbot certs (Let's Encrypt / ZeroSSL) via `certbot delete`
- Removes old cert files (Cloudflare / Custom) from `/etc/nginx/ssl/`
- Cleans all SSL directives from Nginx config (listen 443, ssl_certificate, HSTS, http2, etc.)
- `remove-ssl.sh` rewritten to use `cleanup_old_ssl()` — now handles all SSL types, not just certbot

### Cloudflare SSL UX Improvements (`modules/ssl/install-ssl-cloudflare.sh`)

- **No more Ctrl+D**: Paste auto-detects `-----END CERTIFICATE-----` / `-----END PRIVATE KEY-----` markers
- **File path input**: Option to provide cert/key file paths instead of pasting
- **Step-by-step guide**: Detailed 8-step instructions for creating Origin Certificate on Cloudflare dashboard
- **Better validation**: Shows SAN domains from cert, cleans up files on validation failure
- **Sudoers fix** (`install-wp.sh`): Changed `%www-data` to `ALL ALL` — PHP-FPM runs as domain user, not www-data

### Database Import — Table Prefix Check (`modules/database/import-domain.sh`)

After importing a database into a WordPress domain, the script now detects table prefix mismatches:

- Reads `$table_prefix` from `wp-config.php`
- Detects actual prefix from imported tables (finds `*_options` table)
- If mismatched, offers 3 options:
  1. Update `wp-config.php` to match DB (recommended, with backup)
  2. Rename all DB tables to match wp-config + update `wp_options` and `wp_usermeta` meta keys
  3. Skip

### Auto Cache Purge on Import & Permission Fix (`core/helpers.sh`, `modules/database/import-domain.sh`, `modules/domain/fix-permission.sh`, `modules/optimize/permission-fix.sh`)

- Added `purge_wp_cache()` helper in `core/helpers.sh` — clears FastCGI cache, Valkey/Redis, WP object cache, and reloads PHP-FPM OPcache
- Called automatically after DB import (WordPress domains only)
- Called automatically after fixing permissions (single domain and all-domains)

### WordPress Cache Purge Button — Complete Rewrite (`templates/wp-mu-plugins/shieldpress-cache-purge.php`, `bin/process-purge-signals`)

**BUG — White screen when clicking Purge Cache**
- Old URL `admin.php?shieldpress_purge=1` has no page handler → blank page
- Fix: Changed to `admin-post.php?action=shieldpress_purge` with `wp_safe_redirect()` back to referrer

**BUG — Purge never works due to 3 layered restrictions**
- `exec()` disabled via `php_admin_value[disable_functions]` in PHP-FPM pool → Method 1 (sudo script) always fails
- `open_basedir` restricts PHP to domain directory → `is_dir('/var/cache/nginx/...')` returns false → Method 2 (direct delete) fails
- `PrivateTmp=true` in systemd PHP-FPM service → PHP's `/tmp` is isolated from system `/tmp` → file signal to `/tmp` invisible to cron

**Fix — Domain tmp file signal approach:**
- PHP writes signal file to `$DOMAIN_PATH/tmp/.purge-cache` (always accessible: within `open_basedir`, not affected by `PrivateTmp`, no `exec` needed)
- Cron job (`/etc/cron.d/shieldpress-cache-purge`) runs every minute as root, scans `/home/domains/*/tmp/.purge-cache`, executes actual cache purge
- New script: `bin/process-purge-signals` — processes signal files and runs `purge-fastcgi-cache`
- `auto-purge.sh` and `install-wp.sh` updated to setup cron job automatically

**BUG — Always shows "success" even when purge fails**
- Fix: `purge()` returns `'ok'` or `'fail'`; notice shows green success or red error with fix instructions

**UI — Icon**: Changed from emoji to WordPress dashicon `dashicons-update`

---

## v1.2.9 — 2026-07-31 - Monitor Metrics Sync & Bug Fixes

### WordPress Install Fix (`modules/wordpress/helpers.sh`, `modules/wordpress/install-wp.sh`)

**Problem:** Installing WordPress fails with `ERROR: PHP socket not found: /var/opt/remi/php84/run/php-fpm/.sock` — domain name missing from socket path.

**Root cause:** `select_domain()` in `helpers.sh` correctly computes `CLEAN_DOMAIN` at line 48 via `domain_to_clean()`, but then line 69 overwrites it with `grep "^CLEAN_DOMAIN=" domain.env` which returns empty because `domain.env` was never created with a `CLEAN_DOMAIN=` line.

**Fix (3 files):**
- `modules/wordpress/helpers.sh` — Only overwrite `CLEAN_DOMAIN` if grep returns a non-empty value
- `modules/wordpress/reset-password.sh` — Same fix
- `modules/domain/helpers.sh` — Added `CLEAN_DOMAIN=` to `create_domain_env()` template so future domains include it

### ShieldPress Monitor — Full Metrics Parity with VPS Agent (`modules/shieldpress/shieldpress-monitor.sh`)

`shieldpress-monitor.sh` now collects all metrics that `vps-agent.sh` (standalone agent) already had, achieving full parity. Added 10 new collection functions:

| Function | Data collected |
|----------|---------------|
| **OS Info** (in `collect_system_metrics`) | `os.name`, `os.version`, `os.kernel`, `os.arch` |
| **CPU Model** (in `collect_system_metrics`) | `cpu.model` from `/proc/cpuinfo` |
| **Disk I/O** (in `collect_system_metrics`) | `disk.read_kbps`, `disk.write_kbps` — sampled from `/proc/diskstats` (combined 1s sample with network bandwidth, no extra sleep) |
| `collect_versions_json()` | 15 software versions (nginx, mysql, mariadb, postgresql, redis, nodejs, python, docker, composer, npm, git, openssl, curl, apache, litespeed) + `php_versions` array with per-version status |
| `collect_security_config_json()` | `firewall_type`, `firewall_status`, `selinux`, `apparmor`, `open_files_limit`, `max_processes`, `ntp_synced`, `timezone` |
| `collect_top_processes_json()` | Top 15 processes by CPU usage (pid, user, cpu%, mem%, cmd) |
| `collect_listening_ports_json()` | Up to 30 listening ports with process names from `ss -tlnp` |
| `collect_docker_containers_json()` | Running containers (name, image, status, ports) from `docker ps` |
| `collect_current_users_json()` | Currently logged-in users from `who` |
| `collect_recent_logins_json()` | Last 10 logins from `last` |
| `collect_logs_json()` | 10 log types (nginx error/access, apache error/access, mysql, mysql slow, redis, php-fpm, fail2ban, syslog) — last 50 lines each, JSON-encoded via python3 using env vars for safe escaping |

Also added Valkey/valkey-server detection for `services.redis` status.

### Remote Commands Bug Fixes

**BUG 1 — Route conflict (CRITICAL)** (`api-shieldpress/src/routes/vps/index.ts`)
- `GET /commands/pending` was registered AFTER `GET /:id` — Express matched `/:id` first with `id="commands"` → 404. **All remote commands were broken.**
- Fix: Moved `/commands/pending` and `/commands/:commandId/result` routes before `/:id`

**BUG 2 — OPcache reset ineffective** (`shieldpress-monitor.sh`)
- `_cmd_clear_opcache()` ran `php -r 'opcache_reset()'` from CLI, which only resets the CLI process's OPcache, not PHP-FPM's web OPcache
- Fix: Now reloads PHP-FPM service(s) via `systemctl reload` to actually clear web OPcache

**BUG 3 — Redis CLI mismatch** (`shieldpress-monitor.sh`)
- `clear_redis` used `redis-cli` but ShieldPress VPS installs Valkey (Redis fork) which provides `valkey-cli`
- Fix: Checks `valkey-cli` first, falls back to `redis-cli`

**BUG 4 — Valkey service not detected** (`shieldpress-monitor.sh`)
- `restart_redis` only checked `valkey`, `redis`, `redis-server` — missed `valkey-server` (AlmaLinux service name)
- Fix: Checks all 4 service names: `valkey`, `valkey-server`, `redis`, `redis-server`. Falls back to `list-unit-files` if none are active.

**BUG 7 — Nginx cache clears all domains** (`shieldpress-monitor.sh`)
- `clear_nginx_cache` ran `find /var/cache/nginx -type f -delete` (all domains) even when API sends a specific `domain` parameter
- Fix: When `domain` is specified, only clears `/var/cache/nginx/${clean_domain}/`

**Affected files:**
- `modules/wordpress/helpers.sh` — Safe `CLEAN_DOMAIN` override
- `modules/wordpress/reset-password.sh` — Same fix
- `modules/domain/helpers.sh` — Added `CLEAN_DOMAIN` to `domain.env` template
- `modules/shieldpress/shieldpress-monitor.sh` — 10 new metric collectors, 4 remote command bug fixes
- `api-shieldpress/src/routes/vps/index.ts` — Route order fix

---

## v1.2.8 — 2026-07-23 - PHP-FPM Boot Crash Fix

### Bug Fix: PHP-FPM fails to start when slowlog directory is missing

**Problem:** After server reboot or directory cleanup, PHP-FPM (all versions) crashes with:
```
ERROR: Unable to create or open slowlog(/var/shieldpress/logs/php-slow/...-slow.log): No such file or directory
ERROR: FPM initialization failed
```
This causes **502 Bad Gateway** for all sites. The slowlog directory `/var/shieldpress/logs/php-slow/` was only created when running ShieldPress menu (`ensure_shieldpress_dirs()`) or adding a domain — not guaranteed to exist at boot time.

**Fix (3 changes):**

1. **`modules/domain/helpers.sh`** — `create_php_pool()` now runs `mkdir -p "$SLOW_LOG_DIR"` before writing pool config, ensuring the directory exists every time a pool is created or rebuilt.

2. **`modules/install/install-stack.sh`** — `install_php()` now calls `ensure_shieldpress_dirs()` before validating and starting PHP-FPM, preventing crash during initial install.

3. **`modules/install/install-stack.sh`** — NEW: Creates `/etc/tmpfiles.d/shieldpress.conf` so systemd automatically creates all ShieldPress directories (`/var/shieldpress/logs/`, `/var/shieldpress/logs/php-slow/`, `/var/shieldpress/logs/malware/`, `/var/shieldpress/data/`) at every boot, before any service starts. This is the root fix — PHP-FPM will never crash due to missing directories again.

**Affected files:**
- `modules/domain/helpers.sh` — Added `mkdir -p` in `create_php_pool()`
- `modules/install/install-stack.sh` — Added `ensure_shieldpress_dirs()` in `install_php()`, added tmpfiles.d setup

**Hotfix for existing servers:**
```bash
mkdir -p /var/shieldpress/logs/php-slow
systemctl start php84-php-fpm
```

---

## v1.2.7 — 2026-07-18 - Security Hardening, Monitoring & Upgrade Safety

### PostgreSQL Manager Improvements (`modules/database/pg-menu.sh`)

**Database List — shows database size**
- `pg_list_db()` now queries `pg_size_pretty(pg_database_size())` for each database
- Output: `db_name | 15 MB | user db_user | created 2024-12-15`
- Falls back to `N/A` if PostgreSQL is unreachable

**Configure Auto Backup — reworked**
- **Before:** Single prompt for HH:MM time, always daily, hardcoded 14-day age-based retention
- **After:** 3 prompts, all with defaults for quick Enter-through:

| Prompt | Input | Default |
|--------|-------|---------|
| Backup hour | 0-23 | 23 |
| Frequency | 1=Daily, 2=Weekly (Sunday), 3=Monthly (1st) | 1 (Daily) |
| Retention | Number of backups to keep | 7 |

- Backup script now uses file-count retention (keeps N newest files) instead of age-based deletion
- `ensure_pg_backup_script()` accepts retention parameter, generates script with `ls -1t | tail -n +$(($KEEP + 1)) | xargs rm`

### Backup & Restore Menu Simplified (`modules/backup/backup-menu.sh`)

- **Before:** 11 items split into 4 sections (BACKUP, SCHEDULE, REMOTE & CLOUD, MANAGE) with `sp_section` headers
- **After:** Flat menu with all 11 items numbered 1-11 + 0 (Back), no section grouping
- All functionality and order preserved

### Upgrade Manager — Safety Mechanisms (`modules/upgrade/upgrade-gate.sh`) — MAJOR

**Graceful Stop (`graceful_stop_service()`)** — NEW

Replaces hard `systemctl stop` across all upgrade scripts. Each service uses the safest shutdown method with timeout fallback:

| Service | Graceful method | Fallback |
|---------|----------------|----------|
| Nginx | `nginx -s quit` (finish current requests) | `systemctl stop` after 30s |
| MariaDB | `mysqladmin shutdown --wait=3` (drain connections) | Force stop after 30s |
| PostgreSQL | `pg_ctl stop -m smart` (wait for clients) | Fast mode → force stop |
| PHP-FPM | `kill -QUIT` / SIGQUIT (finish requests) | `systemctl stop` after 30s |
| Node.js/PM2 | `pm2 stop all` before upgrade | `pm2 restart all` after |

Shows active connection/query count before stopping. Displays wait time.

**Auto-Rollback (`auto_rollback()`)** — NEW

When upgrade fails (command error or post-upgrade validation failure), the system:

1. Asks confirmation (default = yes, Enter to rollback)
2. Restores config snapshot (extracts tar.gz, overwrites all config files)
3. Restores database dump if available (MariaDB: `gunzip | mysql`, PostgreSQL: `gunzip | psql`)
4. Restarts service with restored config and validates
5. Sends Telegram notification about rollback
6. Logs everything to `upgrade.log`

If user declines rollback, shows paths to snapshot and dump for manual restore.

**`pre_upgrade_actions()` updated** — Now exports `_ROLLBACK_SNAPSHOT` and `_ROLLBACK_DUMP` paths for use by auto-rollback.

**`upgrade_service()` updated** — Handles both scenarios:
- Upgrade command fails → prompt rollback
- Upgrade succeeds but validation fails → prompt rollback

**Files changed:**
- `modules/upgrade/upgrade-gate.sh` — Added `graceful_stop_service()`, `auto_rollback()`, updated `pre_upgrade_actions()`, `upgrade_service()`
- `modules/upgrade/upgrade-nginx.sh` — Uses `graceful_stop_service nginx`
- `modules/upgrade/upgrade-mariadb.sh` — Uses `graceful_stop_service mariadb`
- `modules/upgrade/upgrade-postgresql.sh` — Uses `graceful_stop_service postgresql`
- `modules/upgrade/upgrade-php.sh` — Uses `graceful_stop_service phpXX`
- `modules/upgrade/upgrade-nodejs.sh` — Graceful `pm2 stop all` before upgrade, checks restart status after

### Monitoring Center — 3 New Features (`modules/monitor/monitor-menu.sh`)

Menu expanded from 8 to 11 options.

**7) Log Viewer** — NEW

Multi-type, multi-domain log viewer with 2-step flow:

Step 1 — Choose log type:
1. Nginx Access Log (per domain)
2. Nginx Error Log (per domain)
3. PHP-FPM Error Log (select PHP version)
4. PHP Slow Log (per domain)
5. MariaDB / MySQL Log
6. PostgreSQL Log (file or journalctl fallback)
7. Nginx Global Error Log

Step 2 — Choose view mode:
- Last 50 lines
- Last 100 lines
- Realtime (`tail -f`, Ctrl+C to stop)

Shows file path, size and total line count before viewing.

**8) Service Status Dashboard** — NEW

Real-time status of all services in one view:
- Nginx, PHP-FPM (per version with domain count), MariaDB, PostgreSQL, Valkey, Redis
- Node.js version, PM2 online app count
- Firewalld, Fail2Ban, Cron, SSH
- Memory usage per service (via systemd MemoryCurrent)
- Server uptime
- Color coded: green = running, red = stopped

**9) Domain Health Check** — NEW

Curl-based health check for all domains:
- Checks both HTTP and HTTPS via localhost (bypasses DNS with `Host` header and `--resolve`)
- Shows HTTP status code, HTTPS status code, response time
- Color coded: 2xx/3xx = green, others = red
- Summary: Total / OK / Failed count
- Lists failed domains with status codes
- 5s connect timeout, 10s max per domain

### Security Center — 4 New Features (`modules/security/security-menu.sh`)

Menu expanded from 14 to 18 options.

**11) Fail2ban Nginx Protection** — NEW

Creates 2 fail2ban jails for Nginx:

| Jail | Trigger | Threshold | Ban time |
|------|---------|-----------|----------|
| `nginx-badbots` | 403/404 errors | 30/60s | 1 hour |
| `nginx-5xx` | 500/502/503/504 errors | 15/120s | 2 hours |

- Auto-detects log paths for all domains (`/var/log/nginx/domains/*/access.log`)
- Ignores static file requests (css, js, images) to prevent false positives
- Whitelists current SSH IP
- Tests config before restart

**12) Fail2ban Nginx Manager** — NEW

- Shows banned IP count per jail
- View all banned IPs
- Unban specific IP (searches both jails)
- Disable all Nginx jails (removes config files)

**16) SSH Hardening** — NEW

Dashboard shows current SSH config (port, password auth status, authorized key count).

**Change SSH Port:**
- Validates port 1024-65535, checks port not already in use
- Opens new port in firewall BEFORE changing sshd (prevents lockout)
- Updates SELinux policy if present
- Tests `sshd -t` before restart — auto-reverts sshd_config if test fails
- Closes old port AFTER successful restart
- Updates fail2ban SSH jail port
- Backs up sshd_config before every change

**Disable Password Auth:**
- Checks `authorized_keys` first — if 0 keys found, REFUSES with instructions to add SSH key
- Only allows disable when keys exist
- Tests + auto-reverts on failure

**Enable Password Auth:**
- Re-enables password login, tests + auto-reverts on failure

**17) Auto-block Attackers** — NEW

One-click scan of all domain access logs:
- Finds IPs exceeding request threshold (default 200, customizable)
- Finds IPs with >100 4xx errors
- Displays table: HITS | IP | ACTION
- Skips protected IPs (SSH IP, localhost, private ranges, server IP)
- Skips already-blocked IPs
- Blocks via firewalld rich rules
- Logs all actions to IP block history
- Sends Telegram notification with count

---

## v1.2.4 — 2026-07-16 - Smart Backup & Remote Storage Overhaul

### Remote Backup: Auto-Install & Simplified Setup (`modules/backup/remote-backup.sh`) — REWRITTEN

**Problem:** Selecting "Configure S3 / Google Drive / OneDrive" required rclone to be pre-installed and used interactive `rclone config`, which is complex on headless servers.

**Now:**
- **Auto-install rclone** — Detects OS (dnf/yum/apt), falls back to official install script if package manager fails
- **S3 paste-key setup** — User selects provider (AWS, Cloudflare R2, DO Spaces, Backblaze B2, MinIO), pastes Access Key + Secret Key + Bucket. Script writes `rclone.conf` directly, no interactive prompts
- **Google Drive headless support** — 3 auth methods:
  1. Service Account JSON (upload key file)
  2. OAuth Token (run `rclone authorize "drive"` on local machine, paste token on server)
  3. OAuth Interactive (server has browser)
- **OneDrive headless support** — Same token-paste flow for servers without browser
- **New options:** Delete local backup after upload (`DELETE_LOCAL_AFTER_UPLOAD`), View Remote Storage info, Edit Options without reconfiguring remote
- Auto-tests connection after configuration

### Backup Menu Restructured (`modules/backup/backup-menu.sh`)

- **Before:** 13 flat items, no grouping
- **After:** 11 items in 4 visual sections: BACKUP, SCHEDULE, REMOTE & CLOUD, MANAGE
- 3 auto-backup menus (DB/Files/Full) consolidated into unified **Auto Backup Setup** submenu (`auto-backup.sh`) with "View All Schedules" and "Remove a Schedule"

### Smart Daily Backup — Incremental Mode (NEW)

When selecting **Daily** frequency for auto-backup, a new option appears:

**WordPress — Smart mode:**
- Only backs up `wp-content/themes/`, `wp-content/plugins/`, `wp-content/uploads/`
- Skips WP core files (`wp-admin/`, `wp-includes/`, `wp-*.php`) — download from wordpress.org to restore
- File naming: `files_wp-content_*.tar.gz` / `full_incr_*.tar.gz`

**Laravel — Incremental mode:**
- Only files changed in last 24h (`find -mmin -1440`)
- Skips: vendor, node_modules, .git, bootstrap/cache, storage/framework/cache|sessions|views, storage/logs
- If no files changed → skip backup, log `SKIP: no files changed in 24h`

**Node.js / Next.js — Incremental mode:**
- Only files changed in last 24h
- Skips: node_modules, .git, .next, .nuxt, dist, build, .cache, .turbo

DB dump is always full regardless of mode. Incremental files have separate naming (`files_incr_*`, `full_incr_*`) so retention prune doesn't mix with full backups.

**Files changed:** `auto-backup-files.sh`, `auto-backup-full.sh`, `_backup_helper.sh` (`archive_source_incremental()`)

### Per-Domain Backup Config — `backup.env` (NEW)

Each domain now has `<domain>/config/backup.env`, auto-generated when creating a domain with defaults matching the app type.

| Config | Purpose |
|--------|---------|
| `BACKUP_ENABLED=0` | Skip this domain entirely (manual + auto) |
| `BACKUP_PATHS=src,config,routes` | Override: only backup these paths (relative to public_html) |
| `BACKUP_EXCLUDE=coverage,test,*.map` | Additional excludes (appended to app-type defaults) |
| `INCR_EXCLUDE=tmp,temp` | Extra excludes for incremental/daily mode only |
| `BACKUP_RETENTION=5` | Override global retention for this domain |

Priority: `BACKUP_PATHS` set → custom targeted backup. Empty → app-type defaults.
Users customize by editing `nano /home/domains/myapp_com/config/backup.env`.

**Files changed:** `modules/domain/helpers.sh` (`create_backup_env()`), `modules/domain/add-domain.sh`, `modules/backup/_backup_helper.sh` (`load_backup_config()`, `build_exclude_opts()`, `build_find_excludes()`, updated `archive_source_to_file()`, `archive_source_incremental()`), `auto-backup-files.sh`, `auto-backup-full.sh`

### Exclude Lists Synchronized & Extended

Added missing excludes across all backup methods (manual, auto-full, auto-files, helper):

| App Type | Added Excludes |
|----------|---------------|
| Laravel | `bootstrap/cache/`, `storage/framework/cache/data`, `storage/framework/sessions/`, `storage/framework/views/`, `backup/` |
| Node.js | `build/`, `.cache/`, `.turbo/`, `backup/` |

### Bug Fixes

- **Auto DB backup missing remote upload** — Generated cron script in `auto-backup-db.sh` now calls `remote_upload_backup "$FILE" "db"` (files and full already had it)
- **Restore can't see encrypted backups** — `restore-site.sh` now lists both `*.tar.gz` and `*.enc` files, shows `[ENCRYPTED]` tag, auto-decrypts before extraction
- **Telegram backup WordPress-only** — `backup-telegram.sh` removed dependency on `modules/wordpress/helpers.sh`, now uses generic `backup_db_to_file()` + `archive_source_to_file()` from `_backup_helper.sh`. Works with WordPress, Laravel, and Node.js
- **Telegram cron hardcoded WP paths** — `run_cron()` replaced `mysqldump` + `cp wp-content` with generic helpers
- **`DELETE_LOCAL_AFTER_UPLOAD` support** — `_backup_helper.sh` `load_remote_config()` + `remote_upload_backup()` now reads and acts on this config. Only deletes local file when ALL remote uploads succeed

---

## 2026-07-14 - PostgreSQL Manager Improvements

### Moved: PostgreSQL Install & Management to DB Manager
- PostgreSQL can now be installed directly from **Database Manager → PostgreSQL Manager** (no longer requires going through Laravel Manager)
- When PostgreSQL is not installed, the PostgreSQL Manager menu shows an "Install PostgreSQL" option instead of just a warning
- When creating a DB and PostgreSQL is not installed, auto-prompts to install immediately
- Removed "Install PostgreSQL" (option 2) and "PostgreSQL Manager" (option 5) from Laravel Manager menu
- Laravel Manager renumbered from 20 to 18 options

### Fixed: "could not change directory to /root: Permission denied"
- Added `cd /tmp` before all `runuser -u postgres` commands in both `pg-menu.sh` and `laravel-menu.sh`
- Affected functions: create DB, delete DB, change password, backup
- The error was cosmetic (DB operations still succeeded) but now fully resolved

**Files changed:**
- `modules/database/pg-menu.sh` — Added `install_postgresql_stack()`, `configure_shieldpress_postgresql()`, updated menu flow, fixed `cd /tmp`
- `modules/laravel/laravel-menu.sh` — Removed PostgreSQL menu items, renumbered, fixed `cd /tmp`

---

## 2026-07-14 - Directory Restructure & Nginx Password Protection

### Architecture: Directory Restructure (50+ files)

**Problem:** `/opt/shieldpress` mixed source code with runtime data (logs, backups, database lists), making updates risky and disk management unclear.

**New Structure:**
- `/opt/shieldpress/` — Source code only (scripts, modules, templates)
- `/var/shieldpress/logs/` — All ShieldPress operational logs (domain, backup, ssl, monitor, php-slow, malware, etc.)
- `/var/shieldpress/data/` — Runtime data (auth metadata, laravel-databases, tmp-backups, valkey auth, databases.list)
- `/home/backup-all/` — Global backups (replaces `/opt/shieldpress/backups-global/`)
- `/home/domains/{domain}/logs/` — Per-domain nginx access/error logs (replaces `/var/log/nginx/domains/`)

**New Files:**
- **`core/paths.sh`** — Centralized path constants sourced by all modules. Defines `LOG_DIR`, `DATA_DIR`, `BACKUP_GLOBAL_DIR`, `DATA_DIR_AUTH`, `DATA_DIR_LARAVEL_DB`, `DATA_DIR_TMP_BACKUPS`, `LOG_DIR_PHP_SLOW`, `LOG_DIR_MALWARE`, plus helper functions `domain_log_dir()`, `domain_backup_dir()`, `global_backup_dir()`, `ensure_shieldpress_dirs()`, `create_compat_symlinks()`
- **`modules/tools/migrate-paths.sh`** — Interactive migration script: moves data from old locations, updates nginx configs, creates backward-compatible symlinks. Idempotent (safe to run multiple times). Tests `nginx -t` before reload with auto-rollback on failure.

**Backward Compatibility:**
- Symlinks created automatically: `/opt/shieldpress/logs → /var/shieldpress/logs`, `/opt/shieldpress/data → /var/shieldpress/data`, `/opt/shieldpress/backups-global → /home/backup-all`
- Per-domain symlinks: `/var/log/nginx/domains/{domain} → /home/domains/{domain}/logs`
- Auto-migration on first startup after update (detected by checking if `/opt/shieldpress/logs` is a real directory vs symlink)
- Old scripts, cron jobs, and running services continue working via symlinks without restart

**Files Updated (50+):**
- `core/helpers.sh`, `core/logger.sh` — Source `paths.sh`, use `$LOG_DIR`
- `modules/domain/helpers.sh` — Nginx configs now write logs to `/home/domains/{domain}/logs/`, directory structure includes `logs/`, PHP slow logs use `$LOG_DIR_PHP_SLOW`, database paths use `$DATA_DIR`
- `modules/backup/*` (11 files) — All `LOG_FILE` and `mkdir` use `$LOG_DIR`
- `modules/database/*` (14 files) — `$LOG_DIR`, `$DATA_DIR`, `$DATA_DIR_LARAVEL_DB`, `$DATA_DIR_TMP_BACKUPS`
- `modules/wordpress/*` (5 files) — `$LOG_DIR`, systemd heredocs use literal `/var/shieldpress/logs/`
- `modules/monitor/`, `modules/optimize/`, `modules/tools/` (9 files) — `$LOG_DIR`, `$LOG_DIR_PHP_SLOW`
- `modules/security/`, `modules/repair/`, `modules/upgrade/` (8 files) — `$LOG_DIR`
- `modules/laravel/`, `modules/nodejs/`, `modules/disk/`, `modules/ssl/`, `modules/sftp/`, `modules/notification/`, `modules/isolation/`, `modules/clone/`, `modules/email/`, `modules/shieldpress/` — `$LOG_DIR`, `$DATA_DIR`, `$BACKUP_GLOBAL_DIR`
- `modules/install/install-stack.sh` — `$LOG_DIR`, `$DATA_DIR` for valkey auth
- `modules/update/updater.sh` — Migration logic for old-style directories during update
- `shieldpress.sh` — Sources `paths.sh` at startup, calls `ensure_shieldpress_dirs()`, auto-migrates old paths
- `modules/tools/tools-menu.sh` — Added option 10: "Migrate Paths"

### New Feature: Nginx Password Protection (`modules/nginx/nginx-auth.sh`)

**Basic Auth module** for protecting websites with username/password via nginx `auth_basic`.

**Two protection modes:**
1. **Protect specific URL** — Only the specified path requires authentication (e.g. `/admin`, `/wp-login.php`); all other URLs remain public
2. **Protect entire domain** — Every request to the domain requires authentication

**Menu (6 options):**
- **Overview Status** — Shows all domains with ON/OFF status, protection mode, and username
- **View Domain Details** — Full details: status, mode, protected URL, username, password
- **Enable Protection** — Interactive setup: select domain → choose mode → set credentials → inject into nginx config
- **Disable Protection** — Removes auth directives and cleans up htpasswd files
- **Toggle ON/OFF** — Temporarily disable/enable without losing configuration (comments/uncomments nginx directives using `# SP_AUTH_OFF#` prefix)
- **Change Credentials** — Update username/password without reconfiguring

**Implementation details:**
- htpasswd files stored in `/etc/nginx/auth/{domain}.htpasswd` (chmod 640, owned root:nginx)
- Auth metadata stored in `/var/shieldpress/data/auth/{domain}.auth` (chmod 600) — tracks mode, URL, username, password (plaintext for display), status
- Nginx config injection uses marker comments (`# >>> ShieldPress Auth Protection Start/End <<<`) for safe add/remove
- Auto-detects app type from existing config: PHP apps get `fastcgi_pass` with correct socket, Node.js apps get `proxy_pass`, fallback uses `try_files`
- Backs up nginx config before every change, runs `nginx -t`, rolls back automatically on test failure
- Auto-installs `httpd-tools`/`apache2-utils` if `htpasswd` not found
- Added as option 11 in Nginx Manager menu (options 12-15 renumbered)

---

## 2026-07-13 (Part 2) - Security Hardening, Core Framework & New Features

### Security Fixes (Critical)

**Telegram Proxy Removed** (`modules/backup/backup-telegram.sh`)
- Removed hardcoded personal Cloudflare Worker proxy (`telegram.vithanhlamseo.workers.dev`)
- All Telegram API calls now use `TELEGRAM_API_BASE` variable (defaults to `https://api.telegram.org`)
- Consistent with `telegram-notify.sh` which already used the configurable approach

**Restore Site Protection** (`modules/backup/restore-site.sh`)
- Fixed critical bug: `public_html` was deleted BEFORE checking if `files.tar.gz` exists in backup
- Now validates backup archive exists before any destructive operation
- Prevents accidental site deletion from incomplete backup packages

**Source Injection Prevention** (Multiple files)
- Replaced unsafe `source "$file"` with safe `grep | cut` parsing across all modules:
  - `modules/wordpress/helpers.sh` - domain selector + config loading
  - `modules/backup/backup-telegram.sh` - config + domain env loading
  - `modules/database/config-db.sh`, `optimize-db.sh`, `change-pass.sh` - domain loops
  - `modules/database/adminer.sh` - data file loading
  - `modules/wordpress/reset-password.sh`, `staging.sh` - domain/staging env
  - `modules/license/license-core.sh` - license status file
- Prevents privilege escalation from domain user to root via modified `.env` files

**MySQL Password Exposure** (`modules/backup/_backup_helper.sh`)
- Replaced `-u "$DB_USER" -p"$DB_PASS"` with `--defaults-extra-file` temp config
- Database passwords no longer visible in process list (`ps aux`)
- Temp MySQL config files use `chmod 600` and are cleaned up after use

**Credential File Permissions**
- `modules/database/adminer.sh`: Added `chmod 600` for `adminer.env`
- `modules/database/create-db.sh`: Added `chmod 600` for `databases.list`
- `modules/wordpress/install-wp.sh`: Added `chmod 600` for `db.txt`
- `modules/wordpress/reset-password.sh`: Added `chmod 600` for `db.txt`
- `modules/backup/auto-backup-db.sh`: Changed `chmod +x` to `chmod 700` for generated scripts
- `modules/backup/auto-backup-full.sh`: Changed `chmod +x` to `chmod 700` for generated scripts
- `modules/license/license-core.sh`: Added `chmod 600` for `license.key` and `license.status`

**Sudoers Rule Tightened** (`modules/wordpress/install-wp.sh`)
- Changed `ALL ALL=(root) NOPASSWD:` to `%www-data ALL=(root) NOPASSWD:`
- Cache purge script no longer executable by every user on the system

**Firewall Geo-Unblock Fix** (`modules/security/security-menu.sh`)
- `unblock_bot_countries_real()` now only removes rules related to `shieldpress_geo` ipset
- Previously deleted ALL reject rules, destroying user's manual IP blocks

**License Bypass Hardened** (`modules/license/license-core.sh`)
- Replaced loose `grep "VALID"` with strict JSON pattern matching
- Added license key format validation
- Added curl timeout for API calls

**Install Stack Security** (`modules/install/install-stack.sh`)
- Enabled `gpgcheck=1` with GPG key for Nginx repo (was `gpgcheck=0`)
- SELinux: Replaced `semanage permissive -a httpd_t` (full permissive) with targeted `setsebool` flags

### Bug Fixes

**Dashboard Crash** (`shieldpress.sh`)
- Fixed division-by-zero when `RAM_TOTAL=0` (container/VPS edge case)
- Fixed `get_mysql_queries()`: `tr -d 'Queries:'` removed individual chars (e,i,s) from numbers; replaced with `awk`
- Fixed `HEALTH_TEXT` logic: mixed `||` and `&&` without grouping caused incorrect operator precedence
- Quoted all variables throughout: `$PHP_BIN`, `$MODULE_DIR/*`, `$1` in check_service, `$LOG` paths

**Variable Leak Between Domains** (`modules/wordpress/helpers.sh`)
- `select_domain()` loop used `source` inside iteration, leaking vars between domains
- Replaced with `grep` for listing, safe `grep | cut` for loading selected domain

**Malware Scanner Table Prefix** (`modules/wordpress/malware-scan.sh`)
- Hardcoded `wp_options`, `wp_posts`, `wp_users`, `wp_usermeta` now dynamically detect `$table_prefix` from `wp-config.php`
- Sites with custom prefixes are now properly scanned

**Domain Name Inconsistency** (3 files)
- `modules/helpers/domain-utils.sh`: `domain_to_clean()` now truncates to 30 chars (was unlimited)
- `modules/repair/auto-repair.sh`: `CLEAN` now uses `[^a-zA-Z0-9]` regex (was `[^a-zA-Z0-9.-]`)
- Both now consistent with `domain/helpers.sh` `clean_domain_name()`

**Pipe Subshell Exit Code** (`modules/backup/_backup_helper.sh`, `remote-backup.sh`)
- `remote_upload_backup()`: pipe-into-while subshell silently swallowed failures
- Replaced with heredoc-fed while loop so exit codes propagate correctly
- Same fix applied to `remote-backup.sh` `test_remote()` function

**Cache Hit Ratio** (`modules/cache/cache-hit.sh`)
- `grep -c "HIT"` matched URLs containing "HIT" (false positives)
- Changed to `grep -cE '"HIT"'` to match only quoted cache status values

**Cache Warmup Cron** (`modules/cache/warmup-cache.sh`)
- Cron setup created job with `--auto` argument but script had no argument parser
- Added `--auto $DOMAIN` handling for non-interactive cron execution

**Config Domain Grep** (`modules/domain/config-domain.sh`)
- `grep memory_limit` matched commented lines (`;memory_limit`)
- Changed to `grep -E '^[^;]*memory_limit'` to exclude commented-out directives

**Backup Size Calculation** (`modules/backup/list-domain-backup.sh`)
- `awk '{sum+=$1}'` tried to sum human-readable sizes ("1.2G", "500M")
- Replaced with `du -sb` (bytes) then convert to human-readable

**Backup Full Temp Cleanup** (`modules/backup/backup-full.sh`)
- Added `trap 'rm -rf "$TMP"' EXIT INT TERM` for temp directory cleanup
- Replaced predictable `/tmp/` path with `mktemp -d`

**Clone Lock Race Condition** (`modules/clone/clone-menu.sh`)
- Changed lock from `touch` (TOCTOU race) to `mkdir` (atomic)
- Trap now only runs unlock if lock was actually acquired (prevents stealing another process's lock)

**Staging Lock** (`modules/wordpress/staging.sh`)
- Same atomic `mkdir` lock fix as clone-menu

**Install.sh Quoting** (`install.sh`)
- Quoted all `$BASE_DIR` variables in chmod/ln commands

### New Features

**Core Framework** (`core/`)

- **`core/validator.sh`** - NEW: Input validation framework
  - `validate_domain()`, `validate_ip()`, `validate_ipv4()`, `validate_ipv6()`
  - `validate_port()`, `validate_db_name()`, `validate_db_user()`, `validate_username()`
  - `validate_email()`, `validate_hour()`, `validate_php_version()`, `validate_path()`, `validate_url()`
  - Sanitizers: `sanitize_identifier()`, `sanitize_domain_folder()`, `sanitize_sql()`, `sanitize_log()`, `sanitize_filename()`
  - Interactive helper: `ask_validated()` - prompt with retry on validation failure

- **`core/helpers.sh`** - NEW: Shared utility library
  - `clean_domain_name()` - canonical domain-to-folder conversion
  - `read_domain_env()` - safe single-value reader (grep-based, never source)
  - `load_domain_env()` - load all standard domain variables safely
  - `select_domain_interactive()` - interactive domain picker
  - `list_domain_paths()`, `list_domain_names()` - iterators for scripts
  - `set_env_value()` - safe key=value updater for .env files
  - `mysql_defaults_file()` - create temp MySQL auth file (hides password from ps)
  - `get_server_ip()` - IP detection with timeout

- **`core/system-info.sh`** - NEW: Centralized system metrics
  - CPU: `sysinfo_cpu_load()`, `sysinfo_cpu_cores()`
  - Memory: `sysinfo_ram_total_mb()`, `sysinfo_ram_used_mb()`, `sysinfo_ram_percent()`, swap variants
  - Disk: `sysinfo_disk_percent()`, `sysinfo_disk_used()`, `sysinfo_disk_total()`, `sysinfo_disk_free_mb()`
  - Services: `sysinfo_service_active()`, `sysinfo_service_state()`
  - Network: `sysinfo_nginx_connections()`, `sysinfo_open_port_count()`
  - Database: `sysinfo_mysql_queries()`, `sysinfo_db_public()`
  - Cache: `sysinfo_valkey_memory()`, `sysinfo_nginx_cache_active()`, `sysinfo_http3_enabled()`
  - PHP: `sysinfo_php_opcache_enabled()`, `sysinfo_php_jit_enabled()`
  - `collect_system_metrics()` - populate all SYS_* variables in one call

- **`core/logger.sh`** - Implemented shared logging
  - `sp_log()`, `sp_ok()`, `sp_fail()`, `sp_warn()`, `sp_pause()`
  - Backward-compatible aliases: `log()`, `ok()`, `fail()`, `warn()`, `pause()`

**Backup Encryption** (`modules/backup/backup-encrypt.sh`) - NEW
- AES-256-CBC encryption with PBKDF2 key derivation (100k iterations)
- Key management: generate, show, import, backup old keys
- Enable/disable encryption globally (applies to all new backups)
- Manual encrypt/decrypt for existing backup files
- Integrated into `_backup_helper.sh`:
  - `backup_encrypt_enabled()` - check if encryption is active
  - `maybe_encrypt_backup()` - auto-encrypt if enabled
  - `decrypt_for_restore()` - decrypt .enc files for restore
- Encryption status dashboard
- Added as option 13 in Backup & Restore menu

**Server Migration Tool** (`modules/tools/migrate.sh`) - NEW
- **Export Domain**: Creates portable migration package containing:
  - Domain configuration (`domain.env`, `staging.env`)
  - Database dump (MariaDB or PostgreSQL, compressed)
  - Source files archive (`public_html`)
  - SSL certificates (Let's Encrypt or Cloudflare)
  - Nginx vhost configuration
  - Cron jobs related to the domain
  - Migration metadata (version, date, source server)
- **Import Domain**: Restores from migration package:
  - Creates system user and directory structure
  - Restores database (creates DB + user if needed)
  - Restores files with correct ownership
  - Restores Nginx config (validates before reload)
  - Handles both MariaDB and PostgreSQL
  - Supports overwrite of existing domains (with confirmation)
- **Pull from Remote**: SSH-based live migration
  - Connects to remote ShieldPress server
  - Auto-exports domain on remote, downloads package, imports locally
  - Requires SSH key authentication
- Supports encrypted migration packages (integrates with backup encryption)
- Non-interactive `--export-auto` mode for remote pull operations
- Added as option 9 in Tools & Utilities menu

---

## 2026-07-13

### VPS Monitor (`modules/shieldpress/shieldpress-monitor.sh`)

**Site Health Monitoring**
- Added site health check: scans all domains in `/home/domains/*/config/domain.env`
- Detects site type (wordpress, laravel, static) and HTTP status code
- Sends `site_health` array in metrics payload to API:
  ```json
  { "domain": "example.com", "http_status": 200, "type": "wordpress", "healthy": true }
  ```
- Reads real domain name from `domain.env` instead of folder name

**Remote Commands (Pull Model)**
- VPS agent polls `GET /api/vps/commands/pending` every cycle for pending commands
- HMAC signature verification: `sha256(commandId + action + sha256(secret))`
- Strict command whitelist (17 allowed actions, all others rejected):
  - Services: `reload_nginx`, `restart_nginx`, `restart_php_fpm`, `restart_mariadb`, `restart_redis`
  - Cache: `clear_opcache`, `clear_file_cache`, `clear_redis`, `clear_nginx_cache`, `clear_all_cache`
  - WordPress: `wp_maintenance_on/off`, `wp_update_core/plugins/themes`, `wp_clear_transients`
  - Recovery: `auto_recovery`
- Reports results back via `POST /api/vps/commands/{id}/result`
- All commands logged locally

### WordPress Auto-Recovery (`modules/wordpress/wp-auto-recovery.sh`) - NEW

- Standalone module for detecting and fixing 500/502/503/504 errors
- Recovery flow: Clear OPcache -> file cache -> WP transients -> Redis -> Memcached -> Nginx cache -> Restart PHP-FPM -> Reload Nginx
- Reads PHP version from `domain.env` for correct PHP-FPM service restart
- Cooldown 5 minutes per domain to prevent recovery loops
- Telegram notifications on recovery (success/failure)
- 3 modes: `--scan` (one-shot), `--daemon` (continuous every 60s), interactive menu
- Systemd service support (`shieldpress-wp-recovery.service`)
- Added to WordPress Manager menu as option 10

### Install Stack (`modules/install/install-stack.sh`)

- Auto-installs and enables `shieldpress-wp-recovery` systemd daemon during stack installation
- No manual configuration needed - auto-recovery runs immediately after install

### WordPress Menu (`modules/wordpress/wp-menu.sh`)

- Added option 10: "Auto-Recovery (500 Fix)"

---

## Shield Monitor WordPress Plugin (`shieldpress` plugin)

### Push Metrics to API - NEW (`class-shield-monitor-push.php`)

- New class `Shield_Monitor_Push`: pushes WordPress metrics to `POST /api/sites/metrics`
- Runs every 5 minutes via WP-Cron (not every minute - too heavy)
- Caches collected payload for 5 minutes in transient (avoids expensive `collect()` calls)
- Lock mechanism prevents overlapping pushes
- try/catch wrapper with `safe_collect()` fallback on error
- Authenticates with license key as Bearer token
- Payload matches VPS Agent structure: `shieldpress_version`, `source: "wordpress"`, `metrics`, `logins`, `file_changes`, `wordpress` (full WP data)

### 500 Error Prevention Fixes

**WAF Log Bloat Fix** (`class-shield-monitor-waf.php`)
- Changed WAF blocked log from `update_option()` to `set_transient()` with 24h auto-expiry
- Prevents unbounded option growth that exceeds MySQL `max_allowed_packet` causing persistent 500 errors
- URI truncated to 200 chars

**File Monitor Safety** (`class-shield-monitor-file-monitor.php`)
- Table creation check moved to admin/cron only (was running on every `init`)
- Added `safe_scan()` wrapper with try/catch for cron callback
- `maybe_scan_when_cron_overdue()` wrapped in try/catch - scan errors no longer crash admin pages
- Increased admin scan lock from 5 to 30 minutes

**Malware Scanner Safety** (`class-shield-monitor-malware-scanner.php`)
- Table creation check moved to admin/cron only
- Added `safe_scan()` wrapper with try/catch for cron callback
- Added `cleanup_cache` action on daily cleanup hook

**SQL Injection Fix** (`class-shield-monitor-threat-intelligence.php`)
- Fixed unescaped LIKE clause in `external_script_scan()` - now uses `$wpdb->prepare()`

**Dashboard WAF Log Read** (`class-shield-monitor-security-dashboard.php`)
- Updated to read WAF log from `get_transient()` instead of `get_option()` (matches WAF change)

### Integration Files Updated
- `shield-monitor.php`: Added `require_once` for push class
- `class-shield-monitor.php`: Registers push hooks + `cron_schedules` filter
- `class-shield-monitor-activator.php`: Clears push cron on deactivate, cleans up push options on uninstall

---

## API Server (`api-shieldpress`)

### Remote Commands System - NEW

**Prisma Schema** (`prisma/schema.prisma`)
- New model `VpsCommand`: id, vpsId, action, domain, params, signature (HMAC), status, output, createdBy, createdAt, executedAt, expiresAt
- New enum `VpsCommandStatus`: PENDING, EXECUTING, COMPLETED, FAILED, REJECTED, EXPIRED
- Added `commands` relation to `VpsServer`

**VPS Library** (`src/lib/vps.ts`)
- Added `VPS_ALLOWED_COMMANDS` whitelist (17 actions)
- Added `VPS_COMMAND_TTL_MS` (5 minute auto-expiry)
- Added `signVpsCommand()`: `sha256(commandId + action + secretHash)`

**API Endpoints** (`src/routes/vps/index.ts`)
- `POST /api/vps/:id/commands` - Dashboard creates command (JWT auth, rate limited to 10 pending)
- `GET /api/vps/commands/pending` - VPS agent polls for commands (Bearer auth, auto-expires old commands)
- `POST /api/vps/commands/:commandId/result` - VPS agent reports result (Bearer auth)
- `GET /api/vps/:id/commands` - Dashboard views command history (JWT auth)

**Migration required:** `npx prisma migrate dev --name add-vps-commands`

---

## Web App (`app-shieldpress`)

### VPS Detail Page Auto-Refresh

- Auto-refreshes data every 2 minutes without page reload
- Countdown timer displayed next to refresh button (e.g. `1:45`)
- Manual refresh button with spinning icon during fetch
- Silent refresh (no UI flicker) for automatic updates

### Remote Actions Panel - NEW (`VpsActions.tsx`)

- Only shown on VPS running ShieldPress Agent (detected via `shieldpressVersion` in metrics)
- 3 action groups: Services, Cache, WordPress
- 10 action buttons: Reload Nginx, Restart PHP-FPM/MariaDB/Redis, Clear All Cache/OPcache/Redis/Nginx Cache, Clear WP Transients, Auto Recovery
- Real-time status feedback: sending -> pending -> completed/failed
- Polls command results every 2s with 60s timeout
- Toast notifications for success/failure
- Last command output displayed in panel
- Uses `api()` helper with JWT authentication
## v1.3.22 — 2026-09-02 — Off-site PostgreSQL WAL replication
- Added an every-minute systemd replication job for the local pgBackRest repository.
- Added support for S3-compatible, Google Drive, OneDrive and existing rclone
  remotes including FTP/SFTP.
- Kept PostgreSQL archive-push local-first and append-safe; remote failures are
  logged without blocking PostgreSQL WAL archiving.
## v1.3.23 — 2026-09-02 — WAL remote sync packaging fix
- Fixed the executable permission on the systemd WAL remote synchronization script.
## v1.3.24 — 2026-09-02 — SELinux-compatible WAL remote service
- Updated the WAL remote systemd unit to invoke the ShieldPress script through
  `/bin/bash`, avoiding direct execution denial on SELinux-enforcing AlmaLinux.
## v1.3.25 — 2026-09-02 — PostgreSQL streaming replication
- Added asynchronous physical Primary/Standby replication with a physical
  replication slot and restricted `pg_hba.conf` access.
- Added pgBackRest S3 repository configuration, isolated restore verification,
  replication health timer and explicit promote/failover workflow.
- Preserved existing daily backups and kept Laravel single-write to Primary.
