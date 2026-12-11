#!/usr/bin/env python3
"""Exercise the upgrade from copied TLS files to Certbot's live paths."""

import os
from pathlib import Path
import subprocess
import shutil
import tempfile

MODULE = Path(__file__).resolve().parents[1] / 'shieldpress/modules/ssl/repair-nginx-certbot-paths.py'


with tempfile.TemporaryDirectory() as directory:
    root = Path(directory)
    for folder in ('nginx', 'bin', 'le/renewal', 'le/live/www.example.test', 'archive'):
        (root / folder).mkdir(parents=True)
    for tool, script in {
        'nginx': 'if [ -f "$FIXTURE/reject" ] && grep -q /le/live/ "$SSL_NGINX_DIR/example_test.conf"; then exit 1; fi',
        'systemctl': 'echo "$*" >> "$FIXTURE/reloads"',
    }.items():
        path = root / 'bin' / tool
        path.write_text('#!/bin/sh\n' + script + '\n')
        path.chmod(0o755)

    def make_cert(destination):
        destination.mkdir(parents=True, exist_ok=True)
        subprocess.run([
            'openssl', 'req', '-x509', '-newkey', 'rsa:2048', '-nodes',
            '-subj', '/CN=www.example.test', '-addext', 'subjectAltName=DNS:www.example.test,DNS:example.test',
            '-keyout', destination / 'privkey.pem', '-out', destination / 'fullchain.pem',
        ], check=True, capture_output=True)

    make_cert(root / 'archive')
    for file in ('fullchain.pem', 'privkey.pem'):
        (root / 'le/live/www.example.test' / file).symlink_to(root / 'archive' / file)
    shutil.copyfile(root / 'archive/fullchain.pem', root / 'archive/cert1.pem')
    (root / 'le/renewal/www.example.test.conf').write_text(
        'server = https://acme-v02.api.letsencrypt.org/directory\n'
    )

    for domain, provider in (('example', 'letsencrypt'), ('custom', 'custom'), ('missing', 'zerossl')):
        domain_config = root / 'domains' / (domain + '_test') / 'config'
        domain_config.mkdir(parents=True)
        (domain_config / 'domain.env').write_text(f'DOMAIN={domain}.test\nSSL_TYPE={provider}\n')
        copies = root / 'ssl' / (domain + '_test')
        make_cert(copies)
        (root / 'nginx' / (domain + '_test.conf')).write_text(
            f'    ssl_certificate "{copies}/fullchain.pem";\n'
            f'    ssl_certificate_key {copies}/privkey.pem; # Existing comment\n'
        )

    metadata = root / 'domains/example_test/config/domain.env'
    metadata.write_text('DOMAIN=example.test\nSSL_TYPE=custom\n')
    shutil.copyfile(root / 'archive/cert1.pem', root / 'ssl/example_test/fullchain.pem')
    environment = dict(os.environ, FIXTURE=str(root), PATH=f'{root}/bin:{os.environ["PATH"]}',
                       DOMAINS_ROOT=str(root / 'domains'), SSL_NGINX_DIR=str(root / 'nginx'),
                       SSL_LE_DIR=str(root / 'le'), SSL_NGINX_CERT_DIR=str(root / 'ssl'))
    conf = root / 'nginx/example_test.conf'
    originals = {path: path.read_bytes() for path in conf.parent.glob('*.conf')}
    (root / 'reject').touch()
    assert subprocess.run(['python3', MODULE], env=environment).returncode == 1
    assert all(path.read_bytes() == original for path, original in originals.items())
    assert 'SSL_TYPE=custom' in metadata.read_text()
    (root / 'reject').unlink()
    assert subprocess.run(['python3', MODULE], env=environment).returncode == 1
    updated = conf.read_text()
    assert 'SSL_TYPE=letsencrypt' in metadata.read_text()
    assert f'"{root}/le/live/www.example.test/fullchain.pem";' in updated
    assert f'{root}/le/live/www.example.test/privkey.pem; # Existing comment' in updated
    assert all(path.read_bytes() == original for path, original in originals.items() if path != conf)
    reloads = (root / 'reloads').read_bytes()
    (root / 'domains/missing_test/config/domain.env').unlink()
    subprocess.run(['python3', MODULE], env=environment, check=True)
    assert conf.read_text() == updated
    assert (root / 'reloads').read_bytes() == reloads

print('Nginx certificate path migration passed')
