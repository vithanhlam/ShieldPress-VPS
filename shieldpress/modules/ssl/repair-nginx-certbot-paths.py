#!/usr/bin/env python3
"""Reconnect managed Nginx vhosts to their local Certbot renewal lineages."""

import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile


DIRECTIVE = re.compile(r'(?m)^[ \t]*(ssl_certificate(?:_key)?)[ \t]+("?)([^\s";]+)\2[ \t]*;')
ACME_SERVERS = {
    'https://acme-v02.api.letsencrypt.org/directory': 'letsencrypt',
    'https://acme.zerossl.com/v2/DV90': 'zerossl',
}
ACME_TYPES = set(ACME_SERVERS.values())


def certificate_names(path):
    result = subprocess.run(
        ['openssl', 'x509', '-in', str(path), '-noout', '-ext', 'subjectAltName'],
        capture_output=True, text=True, check=True,
    )
    return frozenset(re.findall(r'dns:([^,\s]+)', result.stdout.lower()))


def fingerprint(path):
    return subprocess.check_output(
        ['openssl', 'x509', '-in', str(path), '-noout', '-fingerprint', '-sha256'],
        stderr=subprocess.PIPE,
    )


def archived_certificate(path, live):
    value = fingerprint(path)
    archive = (live / 'fullchain.pem').resolve().parent
    return any(fingerprint(cert) == value for cert in archive.glob('cert[0-9]*.pem'))


def replace_config(path, content):
    with tempfile.NamedTemporaryFile(dir=path.parent, prefix='.ssl-repair-', delete=False) as stream:
        temporary = Path(stream.name)
    try:
        info = path.stat()
        temporary.write_bytes(content)
        os.chown(temporary, info.st_uid, info.st_gid)
        shutil.copystat(path, temporary)
        temporary.replace(path)
    finally:
        temporary.unlink(missing_ok=True)


def repair(domains, nginx, certbot, copies):
    lineages = {}
    for renewal in sorted((certbot / 'renewal').glob('*.conf')):
        live = certbot / 'live' / renewal.stem
        cert, key = live / 'fullchain.pem', live / 'privkey.pem'
        if not all(path.is_symlink() and path.is_file() for path in (cert, key)):
            continue
        try:
            names = certificate_names(cert)
            if names:
                server = re.search(r'(?m)^server[ \t]*=[ \t]*(\S+)', renewal.read_text())
                provider = ACME_SERVERS.get(server[1]) if server else None
                lineages[renewal.stem] = (live, names, provider)
        except subprocess.CalledProcessError:
            continue

    changes = {}
    pending = False
    for env in sorted(domains.glob('*/config/domain.env')):
        if env.is_symlink():
            continue
        env_original = env.read_bytes()
        env_text = env_original.decode()
        values = dict(line.split('=', 1) for line in env_text.splitlines() if '=' in line)
        domain = values.get('DOMAIN', '').strip()
        provider = values.get('SSL_TYPE', '').strip()
        if provider not in ACME_TYPES | {'custom'} or not re.fullmatch(r'[\w.-]+', domain, re.ASCII):
            continue
        clean = re.sub(r'[^a-zA-Z0-9]', '_', domain)
        conf = nginx / (clean + '.conf')
        if not conf.is_file():
            continue
        original = conf.read_bytes()
        config = original.decode()
        prefix = copies / clean
        migration = copies / ('migration-' + env.parents[1].name)
        directives = [match for match in DIRECTIVE.finditer(config)
                      if Path(match[3]).parent in (prefix, migration)]
        if not directives:
            continue
        try:
            paths = {match[1]: Path(match[3]) for match in directives}
            if len(directives) != 2 or len(paths) != 2 or conf.is_symlink():
                raise ValueError('unsupported certificate directives')
            names = certificate_names(paths['ssl_certificate'])
            matches = [name for name, (_, sans, _) in lineages.items() if sans == names]
            if provider == 'custom':
                matches = [name for name in matches if lineages[name][2] and
                           archived_certificate(paths['ssl_certificate'], lineages[name][0])]
                if not matches:
                    continue
            if domain not in names or not matches or (domain not in matches and len(matches) != 1):
                raise ValueError('no unambiguous Certbot lineage with matching DNS names')
            live, _, detected_provider = lineages[domain if domain in matches else matches[0]]
            for match in reversed(directives):
                target = 'fullchain.pem' if match[1] == 'ssl_certificate' else 'privkey.pem'
                config = config[:match.start(3)] + str(live / target) + config[match.end(3):]
            changes[conf] = (original, config.encode())
            if provider == 'custom':
                updated_env = re.sub(r'(?m)^SSL_TYPE=[^\r\n]*', 'SSL_TYPE=' + detected_provider, env_text)
                changes[env] = (env_original, updated_env.encode())
        except (ValueError, subprocess.CalledProcessError) as error:
            print(f'[PENDING] {domain}: {error}', file=sys.stderr)
            pending = True

    if changes:
        subprocess.run(['nginx', '-t'], check=True)
        applied = []
        try:
            for conf, (original, updated) in changes.items():
                if conf.read_bytes() != original:
                    raise ValueError(f'File changed during SSL repair: {conf}')
                replace_config(conf, updated)
                applied.append(conf)
            subprocess.run(['nginx', '-t'], check=True)
            subprocess.run(['systemctl', 'reload', 'nginx'], check=True)
        except (OSError, ValueError, subprocess.CalledProcessError):
            for conf in reversed(applied):
                replace_config(conf, changes[conf][0])
            if applied:
                subprocess.run(['nginx', '-t'], check=True)
                subprocess.run(['systemctl', 'reload', 'nginx'], check=True)
            raise
    print(f'[OK] Nginx certificate paths repaired for {sum(path.suffix == ".conf" for path in changes)} vhost(s)')
    return int(pending)


if __name__ == '__main__':
    try:
        sys.exit(repair(
            Path(os.environ.get('DOMAINS_ROOT', '/home/domains')),
            Path(os.environ.get('SSL_NGINX_DIR', '/etc/nginx/conf.d')),
            Path(os.environ.get('SSL_LE_DIR', '/etc/letsencrypt')),
            Path(os.environ.get('SSL_NGINX_CERT_DIR', '/etc/nginx/ssl')),
        ))
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f'Nginx certificate repair remains pending: {error}')
