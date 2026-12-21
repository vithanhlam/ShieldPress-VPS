#!/usr/bin/env python3
"""Reclaim regenerable application files on pressured filesystems."""
import argparse
import fcntl
import gzip
import importlib.util
import os
from pathlib import Path
import pwd
import re
import stat
import subprocess
import sys
import time

BASE = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('domain_security', BASE / 'core/domain-security.py')
security = importlib.util.module_from_spec(spec)
spec.loader.exec_module(security)

DAY = 86400
MIB = 1024 * 1024
PACKAGE_CACHES = ('.npm/_cacache', '.npm/_logs', '.cache/yarn',
                  '.cache/pnpm', '.local/share/pnpm/store', '.cache/composer/files',
                  '.composer/cache/files', '.yarn/berry/cache')
NEXT_CACHES = tuple(f'public_html/{output}/cache/{name}'
                    for output in ('.next', '.next-release', '.next/standalone/.next',
                                   '.next-release/standalone/.next-release')
                    for name in ('webpack', 'turbopack', 'images', 'fetch-cache'))
LARAVEL_CACHES = ('public_html/storage/framework/views',
                  'public_html/storage/framework/cache/data')
LOGS = ('public_html/storage/logs', '.pm2/logs', '.pm2')
DIRECTORY = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW


def usage(fd):
    fs = os.fstatvfs(fd)
    used = fs.f_blocks - fs.f_bfree
    available = used + fs.f_bavail
    return (100 * used + available - 1) // available if available else 100


def open_directory(root_fd, relative):
    fd = os.dup(root_fd)
    try:
        for part in relative.split('/'):
            child = os.open(part, DIRECTORY, dir_fd=fd)
            os.close(fd)
            fd = child
            if os.geteuid() == 0 and not security.trusted(os.fstat(fd)):
                raise PermissionError("Untrusted shared cache directory")
        return fd
    except OSError:
        os.close(fd)
        raise


def eligible(fd, name, info, kind, cutoff, now):
    if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1 or info.st_mtime >= cutoff:
        return False
    if kind == 'logs':
        # Only rotated archives and Laravel's date-named daily logs.
        return bool(re.search(r'\.log[.-]\d|\.log\.\d|\.log\.gz$|laravel-\d{4}-\d{2}-\d{2}\.log$', name))
    if kind == 'expired':
        try:
            file_fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=fd)
            with os.fdopen(file_fd, 'rb') as stream:
                expiry = stream.read(10)
            return expiry.isdigit() and 0 < int(expiry) < now
        except OSError:
            return False
    if kind == 'views':
        return name.endswith('.php')
    return True


def scan(fd, device, kind, cutoff, now, delete):
    total = count = errors = 0
    for name in os.listdir(fd):
        try:
            info = os.stat(name, dir_fd=fd, follow_symlinks=False)
            if info.st_dev != device:
                continue
            if stat.S_ISDIR(info.st_mode):
                if kind == 'logs':
                    continue
                child = os.open(name, DIRECTORY, dir_fd=fd)
                try:
                    current = os.fstat(child)
                    if current.st_dev != device or (os.geteuid() == 0 and not security.trusted(current)):
                        continue
                    size, files, failed = scan(child, device, kind, cutoff, now, delete)
                    total += size
                    count += files
                    errors += failed
                finally:
                    os.close(child)
            elif eligible(fd, name, info, kind, cutoff, now):
                if delete:
                    # Recheck the inode and freshness before unlinking.
                    current = os.stat(name, dir_fd=fd, follow_symlinks=False)
                    if (current.st_ino, current.st_dev, current.st_mtime_ns, current.st_nlink) != (info.st_ino, info.st_dev, info.st_mtime_ns, info.st_nlink):
                        continue
                    os.unlink(name, dir_fd=fd)
                total += info.st_blocks * 512
                count += 1
        except FileNotFoundError:
            continue
        except OSError:
            errors += 1
    return total, count, errors


def rotate_logs(fd, percent, report=False):
    """Compress a stable snapshot before truncating the same active inode."""
    limit = (10 if percent >= 95 else 20 if percent >= 90 else 50) * MIB
    reclaimed = count = errors = 0
    for name in os.listdir(fd):
        if not name.endswith('.log'):
            continue
        archive = f'{name}.{time.time_ns()}.gz'
        pending = f'.{archive}.partial'
        source_fd = None
        pending_created = False
        try:
            info = os.stat(name, dir_fd=fd, follow_symlinks=False)
            if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1 or info.st_size < limit:
                continue
            if report:
                reclaimed += info.st_blocks * 512
                count += 1
                continue
            source_fd = os.open(name, os.O_RDWR | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=fd)
            before = os.fstat(source_fd)
            if (before.st_dev, before.st_ino, before.st_size, before.st_mtime_ns, before.st_nlink) != (info.st_dev, info.st_ino, info.st_size, info.st_mtime_ns, 1):
                continue
            # A full filesystem may reject the archive. Keep the original in that case.
            out_fd = os.open(pending, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600, dir_fd=fd)
            pending_created = True
            with os.fdopen(out_fd, 'wb') as raw:
                with gzip.GzipFile(fileobj=raw, mode='wb', compresslevel=3) as compressed:
                    remaining = before.st_size
                    while remaining:
                        block = os.read(source_fd, min(MIB, remaining))
                        if not block:
                            raise OSError('Log changed during rotation')
                        compressed.write(block)
                        remaining -= len(block)
                raw.flush()
                os.fsync(raw.fileno())
            current = os.fstat(source_fd)
            named = os.stat(name, dir_fd=fd, follow_symlinks=False)
            if (current.st_size, current.st_mtime_ns, current.st_nlink) != (before.st_size, before.st_mtime_ns, 1) or (named.st_dev, named.st_ino) != (before.st_dev, before.st_ino):
                print(f'  {name}: changed during rotation; retry later.', flush=True)
                continue
            os.rename(pending, archive, src_dir_fd=fd, dst_dir_fd=fd)
            pending_created = False
            os.fsync(fd)
            os.ftruncate(source_fd, 0)
            reclaimed += max(0, before.st_blocks * 512 - os.stat(archive, dir_fd=fd).st_blocks * 512)
            count += 1
        except (OSError, ValueError) as exc:
            print(f'[WARN] Log rotation {name}: {exc}', flush=True)
            errors += 1
        finally:
            if source_fd is not None:
                os.close(source_fd)
            if pending_created:
                try:
                    os.unlink(pending, dir_fd=fd)
                except FileNotFoundError:
                    pass
    return reclaimed, count, errors


def prune_log_history(fd, report=False):
    archives = {}
    for name in os.listdir(fd):
        match = re.fullmatch(r'(.+\.log)\.(\d{19})\.gz', name)
        if match:
            archives.setdefault(match[1], []).append(name)
    total = count = errors = 0
    for names in archives.values():
        for name in sorted(names, reverse=True)[7:]:
            try:
                info = os.stat(name, dir_fd=fd, follow_symlinks=False)
                if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1:
                    continue
                if not report:
                    os.unlink(name, dir_fd=fd)
                total += info.st_blocks * 512
                count += 1
            except FileNotFoundError:
                continue
            except OSError:
                errors += 1
    return total, count, errors


def candidates(stack, logs_only=False):
    if logs_only:
        for relative in LOGS if stack != "shared" else LOGS[1:]:
            yield relative, 'logs'
        return
    for relative in PACKAGE_CACHES:
        yield relative, 'cache'
    if stack == 'nodejs':
        for relative in NEXT_CACHES:
            yield relative, 'cache'
    if stack == 'laravel':
        yield LARAVEL_CACHES[0], 'views'
        yield LARAVEL_CACHES[1], 'expired'
    for relative in LOGS if stack != "shared" else LOGS[1:]:
        yield relative, 'logs'


def worker(domain, stack, mode, logs_only=False):
    root_fd = os.open(domain, DIRECTORY)
    now = time.time()
    errors = 0
    total = 0
    try:
        for relative, kind in candidates(stack, logs_only):
            try:
                fd = open_directory(root_fd, relative)
            except (FileNotFoundError, NotADirectoryError):
                continue
            except OSError as exc:
                print(f'[WARN] {domain.name}/{relative}: {exc}', flush=True)
                errors += 1
                continue
            try:
                if os.geteuid() == 0 and not security.trusted(os.fstat(fd)):
                    print(f'[WARN] Skipping untrusted shared cache: {relative}', flush=True)
                    errors += 1
                    continue
                percent = usage(fd)
                if kind != 'logs' and mode == 'auto' and percent < 90:
                    continue
                critical = percent >= 95 or mode in ('report', 'clean')
                days = (7 if critical else 14) if kind == 'logs' else (1 if critical else 7)
                cutoff = now - days * DAY
                size, files, failed = scan(fd, os.fstat(fd).st_dev, kind, cutoff, now, mode != 'report')
                if kind == 'logs':
                    rotated_size, rotated_files, rotated_errors = rotate_logs(fd, percent, mode == 'report')
                    history_size, history_files, history_errors = prune_log_history(fd, mode == 'report')
                    size += rotated_size + history_size
                    files += rotated_files + history_files
                    failed += rotated_errors + history_errors
                total += size
                errors += failed
                if files or failed:
                    print(f'  {relative}: {files} files, {size / 1048576:.1f} MiB ({failed} errors)', flush=True)
            finally:
                os.close(fd)
    finally:
        os.close(root_fd)
    if mode != "auto" or total or errors:
        print(f'[{"WARN" if errors else "OK"}] {domain.name}: {total / 1048576:.1f} MiB {"reclaimable" if mode == "report" else "removed"}', flush=True)
    return int(bool(errors))


def maintenance_command(command):
    # npm start / yarn start are long-lived production processes, not builds.
    if re.search(rb'(?:^|[/ ])(?:npm|pnpm|yarn)(?:-cli\.js)?(?: |$)', command):
        return bool(re.search(rb'\b(?:install|ci|build|add|update|upgrade|prune|dedupe|rebuild|exec|cache|fetch)\b', command))
    return bool(re.search(rb'(?:^|[/ ])composer(?:\.phar)?(?: |$)|next build|vite build|artisan (?:optimize|config:cache|route:cache|view:cache)', command))


def busy(account, domain):
    # Do not interfere with package-manager or build processes, including root-run Laravel deploys.
    for entry in Path('/proc').iterdir():
        if not entry.name.isdigit():
            continue
        try:
            raw = (entry / 'cmdline').read_bytes().lower()
            command = raw.replace(b'\0', b' ')
            if not maintenance_command(command):
                continue
            cwd = Path(os.readlink(entry / 'cwd'))
            if (entry.stat().st_uid == account.pw_uid or cwd == domain or domain in cwd.parents):
                return True
        except (OSError, ValueError):
            continue
    return False


def warn_pressure(paths, state):
    notified = set()
    for path in paths:
        try:
            fd = os.open(path, DIRECTORY)
            try:
                percent = usage(fd)
                device = os.fstat(fd).st_dev
            finally:
                os.close(fd)
            if device in notified:
                continue
            notified.add(device)
            marker = state / f'disk-{device}'
            if percent < 85:
                marker.unlink(missing_ok=True)
                continue
            level = 95 if percent >= 95 else 90 if percent >= 90 else 85
            if marker.exists() and marker.read_text().strip() == str(level) and time.time() - marker.stat().st_mtime < 21600:
                continue
            print(f'[WARN] Disk usage {percent}% at {path}', flush=True)
            result = subprocess.run(['bash', str(BASE / 'modules/notification/telegram-notify.sh'), 'send', 'server_alert',
                                     'Disk usage high', f'{path}: {percent}% used. Application cache cleanup begins at 90%.'], timeout=25)
            if result.returncode == 0:
                marker.write_text(str(level))
        except (FileNotFoundError, NotADirectoryError):
            continue
        except (OSError, subprocess.TimeoutExpired) as exc:
            print(f'[WARN] Disk alert: {exc}', flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--logs-only', action='store_true')
    parser.add_argument('--domains', type=Path, default=Path('/home/domains'))
    parser.add_argument('--state', type=Path, default=Path('/var/shieldpress/data/application-cleanup'))
    parser.add_argument('mode', choices=('report', 'clean', 'auto', 'worker'))
    parser.add_argument('--domain', type=Path)
    parser.add_argument('--stack', choices=('nodejs', 'laravel'))
    parser.add_argument('--operation', choices=('report', 'clean', 'auto'))
    args = parser.parse_args()
    if args.mode == 'worker':
        if os.geteuid() == 0 or not args.domain or not args.stack or not args.operation:
            parser.error('Worker requires an unprivileged account and application settings')
        return worker(args.domain, args.stack, args.operation, args.logs_only)
    if os.geteuid() != 0:
        parser.error('Run as root')
    args.state.mkdir(mode=0o700, parents=True, exist_ok=True)
    with (args.state / 'cleanup.lock').open('a') as lock, open('/run/lock/shieldpress-node-deploy.lock', 'a') as deploy_lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            fcntl.flock(deploy_lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            print('[INFO] Deployment or cleanup in progress; retry later.')
            return 0
        domains = []
        errors = 0
        for env in sorted(args.domains.glob('*/config/domain.env')):
            domain = env.parent.parent
            try:
                security.domain_control(args.domains, domain.name)
                settings = security.read_settings(env)
                stack = settings.get('APP_TYPE')
                if stack not in ('nodejs', 'laravel'):
                    continue
                account = pwd.getpwnam(settings.get('SYSTEM_USER') or domain.name)
                if account.pw_uid == 0 or Path(account.pw_dir) != domain:
                    raise ValueError('Application account home does not match domain')
                domains.append((domain, stack, account))
            except (OSError, ValueError, KeyError) as exc:
                print(f'[WARN] Skipping {domain.name}: {exc}', flush=True)
                errors += 1
        root_account = pwd.getpwuid(0)
        root_home = Path(root_account.pw_dir)
        if args.mode == 'auto':
            paths = [Path('/'), args.domains, root_home]
            paths.extend(root_home / relative for relative in PACKAGE_CACHES if (root_home / relative).is_dir())
            for domain, stack, _ in domains:
                paths.extend([domain, domain / 'public_html'])
                paths.extend(domain / relative for relative, _ in candidates(stack) if (domain / relative).is_dir())
            warn_pressure(paths, args.state)
        # Older Laravel deploy commands also use root's package caches.
        if root_home.is_dir() and security.trusted(root_home.stat()) and not root_home.is_symlink():
            if args.mode == 'report' or not busy(root_account, root_home):
                errors += worker(root_home, 'shared', args.mode, args.logs_only)
            else:
                print('[INFO] Shared package caches: active maintenance operation; skipped.', flush=True)
        for domain, stack, account in domains:
            if args.mode != 'report' and busy(account, domain):
                print(f'[INFO] {domain.name}: active build or package operation; skipped.', flush=True)
                continue
            result = subprocess.run([sys.executable, '-I', str(Path(__file__).resolve()), 'worker',
                                     '--domain', str(domain), '--stack', stack, '--operation', args.mode] + (['--logs-only'] if args.logs_only else []),
                                    user=account.pw_uid, group=account.pw_gid, extra_groups=[])
            errors += bool(result.returncode)
        return int(bool(errors))


if __name__ == '__main__':
    sys.exit(main())
