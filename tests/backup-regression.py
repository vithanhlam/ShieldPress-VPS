#!/usr/bin/env python3
"""Isolated regression checks; never connects to a real database."""
import os
import pty
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1] / 'shieldpress'
with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    for d in ('bin', 'core', 'data/laravel-databases', 'logs', 'backups'):
        (root / d).mkdir(parents=True)
    (root / 'core/paths.sh').write_text(f'''BASE_DIR='{root}'
DATA_DIR='{root}/data'
LOG_DIR='{root}/logs'
BACKUP_GLOBAL_DIR='{root}/backups'
DOMAINS_ROOT='{root}/domains'
''' + (ROOT / 'core/paths.sh').read_text())
    (root / 'data/laravel-databases/demo.env').touch()
    mock = root / 'bin/runuser'
    mock.write_text('#!/bin/bash\nsleep "${DUMP_DELAY:-0}"\nprintf "partial or complete SQL\\n"\nexit "${DUMP_EXIT:-0}"\n')
    mock.chmod(0o755)
    runner = root / 'bin/laravel-pg-backup'
    runner.write_text((ROOT / 'bin/laravel-pg-backup').read_text().replace(
        'export PATH=', f'export PATH={root}/bin:'))
    runner.chmod(0o755)
    dest = root / 'backups/laravel-postgresql/demo'
    dest.mkdir(parents=True)
    old = dest / 'demo_20000101_000000.sql.gz'
    old.write_bytes(b'previous backup')
    failed = subprocess.run([str(runner), 'demo', '1'], env={**os.environ, 'DUMP_EXIT': '1'}, capture_output=True)
    assert failed.returncode != 0
    assert list(dest.glob('*.sql.gz')) == [old]
    assert not list(dest.glob('.partial.*'))
    assert '[FAIL]' in (root / 'logs/postgresql-backup.log').read_text()
    good = subprocess.run([str(runner), 'demo', '1'], capture_output=True, text=True)
    assert good.returncode == 0, good.stderr
    assert Path(good.stdout.strip()).is_file()
    assert not old.exists()
    subprocess.run(['gzip', '-t', good.stdout.strip()], check=True)
    # Real terminal: animate one line, reserve stdout for the path, and stop
    # before returning. Repeated source upgrades reuse advisory timing safely.
    timing = dest / '.demo.pg-dump-duration'
    assert timing.read_text().strip().isdigit()
    timing.write_text('1\n')
    master, slave = pty.openpty()
    try:
        process = subprocess.Popen([str(runner), 'demo', '1', '--progress', '--local-only'],
                                   env={**os.environ, 'DUMP_DELAY': '1.5'},
                                   stdout=subprocess.PIPE, stderr=slave, text=True)
        output, _ = process.communicate(timeout=5)
        assert process.returncode == 0
        terminal = os.read(master, 65536).decode()
        assert Path(output.strip()).is_file()
        assert 'previous successful run' in terminal
        assert '[|]' in terminal and '[/]' in terminal
        assert 'ETA ~' in terminal and 'taking longer than estimated; still running' in terminal
        assert '\r\x1b[K' in terminal
        assert terminal.rfind('\r\x1b[K') < terminal.index('Dump complete.')
        assert 'backup size:' not in output
    finally:
        os.close(master)
        os.close(slave)
    saved = timing.read_text()
    failed = subprocess.run([str(runner), 'demo', '1'],
                            env={**os.environ, 'DUMP_EXIT': '1'}, capture_output=True)
    assert failed.returncode != 0 and timing.read_text() == saved
    assert not list(dest.glob('.partial.*'))
    # Existing cron invocations automatically resolve the website after update.
    config = root / 'domains/example.test/config'
    config.mkdir(parents=True)
    env_file = config / 'domain.env'
    env_file.write_text('DOMAIN=example.test\nDB_NAME=demo\nDB_CONNECTION=pgsql\n')
    website_backup = config.parent / 'backup/db'
    linked = subprocess.run([str(runner), 'demo', '1', '--progress', '--local-only'],
                            capture_output=True, text=True)
    assert linked.returncode == 0, linked.stderr
    assert Path(linked.stdout.strip()).parent == website_backup
    assert Path(linked.stdout.strip()).is_file()
    assert list(dest.glob('*.sql.gz')), 'Legacy backup must remain available'
    again = subprocess.run([str(runner), 'demo', '1'], capture_output=True, text=True)
    assert again.returncode == 0 and Path(again.stdout.strip()).parent == website_backup
    listing = subprocess.check_output(['bash', '-c', 'source "$1"; list_postgresql_backup_files',
                                       '_', str(root / 'core/paths.sh')], text=True)
    assert str(website_backup) in listing and str(dest) in listing
    env_file.write_text('DOMAIN=example.test\nDB_NAME=demo\nDB_CONNECTION=mysql\n')
    maria_directory = subprocess.check_output(['bash', '-c', 'source "$1"; database_backup_dir mysql demo /fallback',
                                               '_', str(root / 'core/paths.sh')], text=True)
    assert maria_directory.strip() == str(website_backup)
    pg_directory = subprocess.check_output(['bash', '-c', 'source "$1"; database_backup_dir pgsql demo /fallback',
                                            '_', str(root / 'core/paths.sh')], text=True)
    assert pg_directory.strip() == '/fallback'

    # Execute only the updater's staging preservation block in a sandbox fixture.
    oldroot, newroot = root / 'old', root / 'new'
    (oldroot / 'config/config').mkdir(parents=True)
    (newroot / 'config').mkdir(parents=True)
    (oldroot / 'config/config/backup-remote.env').write_text('REMOTE_ENABLED=1\n')
    (oldroot / 'bin').mkdir()
    (oldroot / 'bin/laravel-pg-backup').write_text('#!/bin/bash\nKEEP=13\n')
    (oldroot / 'config/active.env').write_text('live\n')
    (oldroot / 'config/config/active.env').write_text('stale\n')
    updater = (ROOT / 'modules/update/updater.sh').read_text()
    block = updater.split('# Copy directory contents,', 1)[1].split('# preserve persistent directories', 1)[0]
    block = block.split('\n', 1)[1]
    subprocess.run(['bash', '-ec', 'fail(){ echo "$*" >&2; exit 1; };\n' + block],
                   env={**os.environ, 'BASE_DIR': str(oldroot), 'NEW_DIR': str(newroot)}, check=True)
    assert (newroot / 'config/backup-remote.env').read_text() == 'REMOTE_ENABLED=1\n'
    assert (newroot / 'config/active.env').read_text() == 'live\n'
    assert (newroot / 'config/pg-backup-retention').read_text() == '13\n'
    # Updating repeatedly must preserve the active remote config and cron scripts.
    (newroot / 'config/backup-remote.env').write_text('REMOTE_ENABLED=0\n')
    (newroot / 'config/auto-backup').mkdir()
    (newroot / 'config/auto-backup/job.sh').write_text('#!/bin/bash\nexit 0\n')
    for i in range(3):
        nextroot = root / f'update-{i}'
        (nextroot / 'config').mkdir(parents=True)
        subprocess.run(['bash', '-ec', 'fail(){ exit 1; };\n' + block],
                       env={**os.environ, 'BASE_DIR': str(newroot), 'NEW_DIR': str(nextroot)}, check=True)
        assert (nextroot / 'config/backup-remote.env').read_text() == 'REMOTE_ENABLED=0\n'
        assert (nextroot / 'config/auto-backup/job.sh').is_file()
        assert (nextroot / 'config/pg-backup-retention').read_text() == '13\n'
        newroot = nextroot
    # First upgrade is launched by the OLD updater: new migration must repair it.
    migration = (ROOT / 'modules/patches/patches-menu.sh').read_text()
    function = 'patch_recover_backup_config(){' + migration.split('patch_recover_backup_config(){', 1)[1].split('\n}\n', 1)[0] + '\n}\n'
    migrated = root / 'migration'
    (migrated / 'config/config/config').mkdir(parents=True)
    (migrated / 'bin').mkdir()
    (migrated / 'bin/laravel-pg-backup').touch()
    (migrated / 'config/config/config/backup-remote.env').write_text('REMOTE_ENABLED=1\n')
    (migrated / 'config/active.env').write_text('current\n')
    (migrated / 'config/config/active.env').write_text('stale\n')
    subprocess.run(['bash', '-ec', 'patch_applied(){ return 1; }; patch_mark_done(){ :; }; ok(){ :; };\n' + function + 'patch_recover_backup_config\npatch_recover_backup_config'],
                   env={**os.environ, 'BASE_DIR': str(migrated)}, check=True)
    assert (migrated / 'config/backup-remote.env').read_text() == 'REMOTE_ENABLED=1\n'
    assert (migrated / 'config/active.env').read_text() == 'current\n'
    assert os.access(migrated / 'bin/laravel-pg-backup', os.X_OK)
print('PASS: failed dump cleanup, success/retention, nested config recovery')
