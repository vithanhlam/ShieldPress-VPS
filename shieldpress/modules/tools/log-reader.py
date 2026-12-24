#!/usr/bin/env python3
"""Read bounded log snapshots and follow logs without interpreting terminal input."""
import os
import re
import select
import shutil
import stat
import subprocess
import sys
import termios
import textwrap
import time
import tty
from collections import deque
from contextlib import contextmanager

JOURNAL = {
    'journal:shieldpress-menu': ['-t', 'shieldpress-menu', '_UID=0'],
    'journal:ssh': ['-u', 'sshd.service'],
    'journal:mariadb': ['-u', 'mariadb.service'],
    'journal:warnings': ['-p', 'warning'],
}
CONTROL = re.compile(r'[\x00-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069]')
ERROR = re.compile(r'\b(error|critical|fatal|failed|emerg|alert)\b', re.I)
WARNING = re.compile(r'\b(warn|warning|notice)\b', re.I)


def open_log(path):
    # Domain logs can be writable by the website account. Reject links and
    # special files, including when a file is replaced during live viewing.
    parent, filename = os.path.split(path)
    directory = os.open(parent, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        fd = os.open(filename, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=directory)
    finally:
        os.close(directory)
    if not stat.S_ISREG(os.fstat(fd).st_mode):
        os.close(fd)
        raise OSError('Expected a regular log file')
    return os.fdopen(fd, 'rb')


def recent_lines(stream, count):
    # Limit work on large logs, even when an entry has no newline.
    stream.seek(0, os.SEEK_END)
    end = stream.tell()
    start = max(0, end - 4 * 1024 * 1024)
    stream.seek(start)
    if start:
        stream.readline()
    return deque(stream, maxlen=count)


def audit_field(line, name):
    match = re.search(rb'(?:^|[ \x1d])' + name + rb'=(?:"([^"]*)"|([^ \x1d\n]+))', line)
    return (match[1] or match[2] or b'') if match else b'-'


def audit_entries(lines, events):
    # Join SYSCALL, CWD and PATH records. Never render PROCTITLE or EXECVE.
    for line in lines:
        match = re.match(rb'type=(\w+) msg=audit\((\d+)\.\d+:(\d+)\)', line)
        if not match:
            continue
        kind, epoch, serial = match.groups()
        if kind == b'SYSCALL' and audit_field(line, b'key') == b'shieldpress-files':
            timestamp = time.strftime('%Y-%m-%d %H:%M:%S', time.localtime(int(epoch))).encode()
            user = audit_field(line, b'AUID')
            if user == b'-':
                user = audit_field(line, b'auid')
            process = audit_field(line, b'comm')
            action = audit_field(line, b'SYSCALL')
            if action == b'-':
                action = b'syscall=' + audit_field(line, b'syscall')
            status = b'OK' if audit_field(line, b'success') == b'yes' else b'FAILED'
            summary = b' '.join((timestamp, user, b'session=' + audit_field(line, b'ses'),
                                 process, action, status))
            events[serial] = (summary, b'')
            if len(events) > 1000:
                del events[next(iter(events))]
        elif serial in events and kind == b'CWD':
            events[serial] = (events[serial][0], audit_field(line, b'cwd'))
        elif serial in events and kind == b'PATH':
            summary, cwd = events[serial]
            name = audit_field(line, b'name')
            operation = audit_field(line, b'nametype')
            if operation == b'PARENT' or name in (b'-', b'(null)'):
                continue
            if re.fullmatch(rb'(?:[a-fA-F0-9]{2})+', name) and b'name="' not in line:
                name = bytes.fromhex(name.decode('ascii'))
            if not name.startswith(b'/') and cwd:
                name = os.path.join(cwd, name)
            yield b' '.join((summary, operation, name))


def log_entries(source, lines, events=None):
    if source == '/var/log/audit/audit.log':
        yield from audit_entries(lines, {} if events is None else events)
    elif source.endswith(('/commands.tsv', '/logins.tsv')):
        for line in lines:
            fields = line.rstrip(b'\n').split(b'\t', 7)
            if len(fields) != 8:
                continue
            _, stamp, user, address, *details = fields
            if source.endswith('/commands.tsv'):
                session, terminal, directory, command = details
                yield b' '.join((stamp, user, address, b'session=' + session, terminal, directory, command))
            else:
                port, method, fingerprint, origin = details
                yield b' '.join((stamp, user, address, b'port=' + port, method, fingerprint, origin))
    else:
        yield from lines


def journal_command(source, count):
    return ['journalctl', '--no-pager', '--quiet', '-o', 'short-iso',
            '-n', str(count), *JOURNAL[source]]


def display(raw):
    text = CONTROL.sub(' ', raw.decode('utf-8', errors='replace').rstrip('\r\n'))
    if len(text) > 4096:
        text = text[:4096] + ' …'
    color = '31' if ERROR.search(text) else '33' if WARNING.search(text) else '37'
    width = min(78, max(20, shutil.get_terminal_size((78, 24)).columns))
    parts = textwrap.wrap(text, width - 4, break_on_hyphens=False, replace_whitespace=False)
    for part in parts or ['']:
        print(f'\033[36m│\033[0m \033[{color}m{part:<{width - 4}}\033[0m \033[36m│\033[0m', flush=True)


def snapshot(source, limit, query):
    count = 2000 if query else limit
    if source in JOURNAL:
        lines = subprocess.check_output(journal_command(source, count)).splitlines()
    else:
        with open_log(source) as stream:
            if source == '/var/log/audit/audit.log':
                lines = deque(log_entries(source, recent_lines(stream, 50000)), maxlen=count)
            else:
                lines = list(log_entries(source, recent_lines(stream, count)))
    if query:
        lines = [line for line in lines if query in line.lower()][-limit:]
    if not lines:
        print('  No matching entries.' if query else '  No log entries yet.')
    for line in lines:
        display(line)


@contextmanager
def keyboard():
    with open('/dev/tty', 'rb', buffering=0) as terminal:
        state = termios.tcgetattr(terminal)
        try:
            tty.setcbreak(terminal, termios.TCSANOW)
            yield terminal
        finally:
            termios.tcsetattr(terminal, termios.TCSADRAIN, state)


def follow_file(source, terminal, limit):
    stream = open_log(source)
    try:
        events = {}
        initial = recent_lines(stream, 50000 if source == '/var/log/audit/audit.log' else limit)
        for line in deque(log_entries(source, initial, events), maxlen=limit):
            display(line)
        while True:
            if select.select([terminal], [], [], 0.25)[0] and terminal.read(1) in (b'q', b'Q', b'0'):
                return
            try:
                current = os.stat(source, follow_symlinks=False)
            except FileNotFoundError:
                continue
            if not os.path.samestat(current, os.fstat(stream.fileno())):
                stream.close()
                stream = open_log(source)
            elif current.st_size < stream.tell():
                stream.seek(0)
            batch = []
            for _ in range(100):
                line = stream.readline(65536)
                if not line:
                    break
                batch.append(line)
            for line in log_entries(source, batch, events):
                display(line)
    finally:
        stream.close()


def follow_journal(source, terminal, limit):
    command = journal_command(source, limit) + ['--follow']
    with subprocess.Popen(command, stdout=subprocess.PIPE, bufsize=0) as process:
        try:
            while True:
                ready, _, _ = select.select([terminal, process.stdout], [], [])
                if terminal in ready and terminal.read(1) in (b'q', b'Q', b'0'):
                    return
                if process.stdout in ready:
                    line = process.stdout.readline()
                    if not line:
                        return
                    display(line)
        finally:
            process.terminate()


def main():
    mode, count, source = sys.argv[1:]
    limit = int(count)
    query = sys.stdin.buffer.readline().rstrip(b'\n').lower()
    if mode == 'snapshot':
        snapshot(source, limit, query)
    else:
        with keyboard() as terminal:
            print("  Live view   q or Ctrl+C to return", flush=True)
            follow = follow_journal if source in JOURNAL else follow_file
            follow(source, terminal, limit)


if __name__ == '__main__':
    try:
        main()
    except KeyboardInterrupt:
        pass
    except (OSError, subprocess.CalledProcessError, termios.error) as error:
        print(f'  Log unavailable: {error}', file=sys.stderr)
        sys.exit(1)
