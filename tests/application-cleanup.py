#!/usr/bin/env python3
"""Regression checks for age, pressure, and application isolation."""
import gzip
import importlib.util
import os
from pathlib import Path
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1] / 'shieldpress'
spec = importlib.util.spec_from_file_location('cleanup', ROOT / 'modules/disk/application-cleanup.py')
cleanup = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cleanup)

assert cleanup.maintenance_command(b'npm install')
assert cleanup.maintenance_command(b'node /usr/bin/npm-cli.js run build')
assert cleanup.maintenance_command(b'pnpm install')
assert cleanup.maintenance_command(b'php /usr/local/bin/composer install')
assert cleanup.maintenance_command(b'node /app/node_modules/next/dist/bin/next build')
assert not cleanup.maintenance_command(b'npm start')
assert not cleanup.maintenance_command(b'yarn run start')
assert not cleanup.maintenance_command(b'next-server (v16.0.0)')

with tempfile.TemporaryDirectory() as tmp:
    domain = Path(tmp) / 'website'
    domain.mkdir()
    now = time.time()

    def file(relative, days=10, data=b'cache'):
        path = domain / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        os.utime(path, (now - days * 86400, now - days * 86400))
        return path

    npm = file('.npm/_cacache/content-v2/old')
    fresh = file('.npm/_cacache/content-v2/new', 0)
    medium = file('.cache/yarn/v6/cache', 3)
    pnpm = file('.local/share/pnpm/store/v3/files/old')
    hardlink = domain / 'public_html/node_modules/linked'
    hardlink.parent.mkdir(parents=True)
    os.link(pnpm, hardlink)
    next_cache = file('public_html/.next/cache/webpack/old.pack')
    release_cache = file('public_html/.next-release/cache/images/old')
    rotated = file('.pm2/logs/app-out.log.1')
    protected = [file('public_html/.next/server/app.js'), file('public_html/.next-release/standalone/server.js'),
                 file('public_html/.next.deploy-backup.123/cache/webpack/old'), file('public_html/node_modules/pkg/index.js'),
                 file('public_html/vendor/pkg/index.php'), file('backup/db/db.sql.gz'),
                 file('public_html/storage/framework/sessions/id'), file('.pm2/logs/app-out.log')]
    outside = Path(tmp) / 'outside'
    outside.mkdir()
    (outside / 'must-keep').write_text('keep')
    (domain / '.cache/yarn/symlink').symlink_to(outside, target_is_directory=True)

    cleanup.usage = lambda fd: 89
    assert cleanup.worker(domain, 'nodejs', 'auto') == 0
    assert npm.exists() and next_cache.exists()
    assert cleanup.worker(domain, 'nodejs', 'report') == 0
    assert npm.exists() and medium.exists() and rotated.exists()
    cleanup.usage = lambda fd: 90
    assert cleanup.worker(domain, 'nodejs', 'auto') == 0
    assert not npm.exists() and not next_cache.exists() and not release_cache.exists()
    assert fresh.exists() and medium.exists() and rotated.exists() and pnpm.exists()
    cleanup.usage = lambda fd: 95
    assert cleanup.worker(domain, 'nodejs', 'auto') == 0
    assert not medium.exists() and not rotated.exists()
    assert all(p.exists() for p in protected) and hardlink.exists() and (outside / 'must-keep').exists()

    view = file('public_html/storage/framework/views/compiled.php')
    composer = file('.cache/composer/files/pkg/archive.zip')
    expired = file('public_html/storage/framework/cache/data/aa/expired', data=f'{int(now)-100:010d}payload'.encode())
    live = file('public_html/storage/framework/cache/data/aa/live', data=f'{int(now)+10000:010d}payload'.encode())
    session = protected[-2]
    config = file('public_html/bootstrap/cache/config.php')
    assert cleanup.worker(domain, 'laravel', 'clean') == 0
    assert not view.exists() and not composer.exists() and not expired.exists()
    assert live.exists() and session.exists() and config.exists()
    assert cleanup.worker(domain, 'laravel', 'clean') == 0

    # Test rotation with a reduced size threshold without allocating large logs.
    cleanup.MIB = 1024
    active = file('.pm2/logs/large-out.log', 0, b'previous log line\n' * 4000)
    original = active.read_bytes()
    inode = active.stat().st_ino
    with active.open('ab') as writer:
        cleanup.usage = lambda fd: 70
        assert cleanup.worker(domain, 'nodejs', 'report', logs_only=True) == 0
        assert active.read_bytes() == original
        assert cleanup.worker(domain, 'nodejs', 'auto', logs_only=True) == 0
        assert active.stat().st_ino == inode and active.stat().st_size == 0
        archives = list(active.parent.glob('large-out.log.*.gz'))
        assert len(archives) == 1 and gzip.decompress(archives[0].read_bytes()) == original
        writer.write(b'new log line\n')
        writer.flush()
        assert active.read_bytes() == b'new log line\n'
    for number in range(10):
        file(f'.pm2/logs/history.log.{1000000000000000000 + number}.gz', 0)
    assert cleanup.worker(domain, 'nodejs', 'clean', logs_only=True) == 0
    assert len(list(active.parent.glob('history.log.*.gz'))) == 7
    assert fresh.exists() and all(p.exists() for p in protected)
    # A failed compression must leave the active file untouched.
    failure = file('.pm2/logs/failure.log', 0, b'x' * 60000)
    from unittest.mock import patch
    with patch.object(cleanup.gzip, 'GzipFile', side_effect=OSError('disk full')):
        assert cleanup.worker(domain, 'nodejs', 'clean', logs_only=True) == 1
    assert failure.read_bytes() == b'x' * 60000
    assert not list(failure.parent.glob('.failure.log.*.partial'))
    critical = file('public_html/storage/logs/laravel.log', 0, b'x' * 12000)
    cleanup.usage = lambda fd: 90
    assert cleanup.worker(domain, 'laravel', 'auto', logs_only=True) == 0
    assert critical.stat().st_size == 12000
    cleanup.usage = lambda fd: 95
    assert cleanup.worker(domain, 'laravel', 'auto', logs_only=True) == 0
    assert critical.stat().st_size == 0
    assert gzip.decompress(next(critical.parent.glob('laravel.log.*.gz')).read_bytes()) == b'x' * 12000


# Installer is idempotent: test with isolated cron path and mocked system tools.
import subprocess
with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    cron = root / 'cleanup.cron'
    bin_dir = root / 'bin'
    bin_dir.mkdir()
    for command in ('systemctl', 'chown'):
        script = bin_dir / command
        script.write_text('#!/bin/bash\nexit 0\n')
        script.chmod(0o755)
    env = {**os.environ, 'PATH': f'{bin_dir}:{os.environ["PATH"]}',
           'BASE_DIR': str(ROOT), 'DATA_DIR': str(root / 'data'), 'LOG_DIR': str(root / 'logs'),
           'SP_CLEANUP_CRON_FILE': str(cron), 'SP_LOGROTATE_SHIELDPRESS': str(root / 'logrotate.conf')}
    installer = ROOT / 'modules/disk/install-cleanup.sh'
    subprocess.run(['bash', str(installer)], env=env, check=True)
    first = cron.read_text()
    subprocess.run(['bash', str(installer)], env=env, check=True)
    assert first == cron.read_text() and first.count('application-cleanup.py') == 1
    assert (root / 'logrotate.conf').read_text().count('maxsize 50M') == 2
print('PASS: pressure thresholds, cache expiry, protected paths, log rotation/retention, failure recovery, and repeated scheduling')
