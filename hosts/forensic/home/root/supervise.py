"""Bound an omo attempt by durable progress, and contain all its descendants."""
import hashlib
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import time
import uuid


def repeated_calls(paths, threshold=4):
    """Detect consecutive identical actions, ignoring prose-only summaries.

    Restrict this to newly created session files for this attempt. Polling tools
    are deliberately excluded: an unchanged job status is not a reasoning loop.
    """
    for path in paths:
        previous, count = None, 0
        try:
            with path.open() as stream:
                for line in stream:
                    try:
                        row = json.loads(line)
                    except (ValueError, UnicodeError):
                        continue  # the writer may not have finished its last line
                    message = row.get('message', {})
                    if message.get('role') != 'assistant':
                        continue
                    for part in message.get('content', []):
                        if not isinstance(part, dict) or part.get('type') != 'toolCall':
                            continue
                        name = part.get('name')
                        if name not in ('eval', 'bash', 'read', 'grep'):
                            previous, count = None, 0
                            continue
                        args = dict(part.get('arguments', {}))
                        args.pop('summary', None)
                        key = (name, json.dumps(args, sort_keys=True))
                        count = count + 1 if key == previous else 1
                        previous = key
                        if count >= threshold:
                            return True
        except OSError:
            continue
    return False


def checkpoint(case):
    paths = [case / 'analysis/CASE.md', case / 'analysis/timeline.csv']
    for directory in ('analysis/findings', 'report'):
        root = case / directory
        if root.exists():
            paths.extend(p for p in root.rglob('*') if p.is_file() and not p.is_symlink())
    digest = hashlib.sha256()
    for path in sorted(set(paths)):
        try:
            if path.is_symlink() or not path.is_file():
                continue
            digest.update(str(path.relative_to(case)).encode())
            with path.open('rb') as stream:
                for block in iter(lambda: stream.read(1024 * 1024), b''):
                    digest.update(block)
        except OSError:
            continue
    return digest.digest()


def supervise(command, case, limit, poll=30):
    unit = 'coruscant-analyst-' + uuid.uuid4().hex + '.service'
    # A cgroup, unlike a process group, also contains detached RPC daemons and
    # background tools. Stopping an attempt must not leave them consuming slots.
    launch = ['systemd-run', '--quiet', '--wait', '--pipe', '--collect',
              '--unit=' + unit, '--property=Type=exec',
              '--property=KillMode=control-group', '--property=TimeoutStopSec=15s',
              '--working-directory=' + str(case)]
    for key in ('PATH', 'HOME', 'OMO_DISABLE_TELEMETRY', 'DO_NOT_TRACK',
                'SENPI_CODEMODE_RUN_BUDGET_SECONDS'):
        if key in os.environ:
            launch.append('--setenv=' + key + '=' + os.environ[key])
    last = checkpoint(case)
    changed = time.monotonic()
    sessions = Path.home() / '.omo/agent/sessions'
    existing_sessions = set(sessions.glob('**/*.jsonl'))
    child = subprocess.Popen(launch + ['--'] + command)
    interrupted = 0

    def stop(signum, _frame):
        nonlocal interrupted
        interrupted = signum

    previous = {s: signal.signal(s, stop) for s in (signal.SIGINT, signal.SIGTERM)}
    try:
        while child.poll() is None:
            if interrupted:
                return 128 + interrupted
            current = checkpoint(case)
            if current != last:
                last, changed = current, time.monotonic()
            if repeated_calls(set(sessions.glob('**/*.jsonl')) - existing_sessions):
                print('dfir-autonomous: repeated identical tool calls; stopping '
                      'this attempt for a focused resume', file=sys.stderr, flush=True)
                return 75
            if limit and time.monotonic() - changed >= limit:
                print('dfir-autonomous: no durable checkpoint for '
                      f'{limit:g}s; stopping this attempt for a focused resume',
                      file=sys.stderr, flush=True)
                return 75
            try:
                child.wait(timeout=poll)
            except subprocess.TimeoutExpired:
                pass
        return child.returncode
    finally:
        # Also close a daemon left behind by a normally exiting CLI.
        subprocess.run(['systemctl', 'stop', unit], stdout=subprocess.DEVNULL,
                       stderr=subprocess.DEVNULL, timeout=30, check=False)
        try:
            child.wait(timeout=30)
        except subprocess.TimeoutExpired:
            child.kill()
            child.wait()
        for sig, handler in previous.items():
            signal.signal(sig, handler)


if __name__ == '__main__':
    value = os.environ.get('CORUSCANT_PROGRESS_TIMEOUT', '5400')
    if not value.isascii() or not value.isdecimal() or not 0 <= int(value) <= 86400:
        sys.exit('CORUSCANT_PROGRESS_TIMEOUT must be seconds from 0 to 86400 (0 disables)')
    sys.exit(supervise(sys.argv[1:], Path('/shared'), int(value)))
