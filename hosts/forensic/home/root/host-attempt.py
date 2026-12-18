"""Run one omo mission as a session on omo's host, and wait for its real end.

    host-attempt.py SOCKET MISSION_FILE REF_FILE

A session held by a host (`omo host session open`) is not tied to a terminal:
omo's own interface attaches to it (`omo --attach SOCKET --session REF`) to
follow the analyst and talk to it, and leaving the interface does not stop
the session. This opens the session with the mission, writes its reference
to REF_FILE for whoever wants to attach, then waits.

Same contract as `omo -p`: the final answer on stdout, exit 0 when the
session ended `done`, 1 otherwise. The end is the session lifecycle
(`done`, `failed`, `cancelled`) seen twice in a row with nothing queued: an
idle session still waiting on delegated tasks or background commands
(`waiting_children`, `waiting_background`) is woken by omo and is not done.

dfir-autonomous runs it under supervise.py: the host it starts lives in the
attempt's cgroup and goes away with it.
"""
import json
import os
from pathlib import Path
import subprocess
import sys
import time

TERMINAL = ('done', 'failed', 'cancelled')
POLL = 10


def session(socket, *arguments):
    """One `omo host session` call: its JSON line, or None when it failed."""
    done = subprocess.run(['omo', 'host', 'session', *arguments, '--socket', socket],
                          stdin=subprocess.DEVNULL, capture_output=True, text=True, check=False)
    try:
        reply = json.loads(done.stdout.strip().splitlines()[-1])
    except (ValueError, IndexError):
        return None
    return reply if isinstance(reply, dict) else None


def final_answer(socket, ref):
    reply = session(socket, 'read', ref, '--tail', '40') or {}
    for entry in reversed(reply.get('entries') or []):
        message = entry.get('message') or {}
        if message.get('role') != 'assistant':
            continue
        content = message.get('content')
        if isinstance(content, str):
            return content
        text = ''.join(p.get('text', '') for p in content or []
                       if isinstance(p, dict) and p.get('type') == 'text')
        if text.strip():
            return text
    return ''


def main(socket, mission_file, ref_file, poll=POLL):
    opened = session(socket, 'open', '--cwd', os.getcwd(), '--prompt', '@' + mission_file)
    if not opened or opened.get('action') != 'open':
        print('dfir-autonomous: could not open the omo session: '
              + json.dumps(opened)[:600], file=sys.stderr, flush=True)
        return 1
    # The durable id survives a parked session; the routing id does not.
    ref = opened.get('durableSessionId') or opened['sessionId']
    Path(ref_file).write_text(ref)

    settled, lost, state, failure = 0, 0, None, None
    while settled < 2:
        time.sleep(poll)
        reply = session(socket, 'state', ref)
        current = (reply or {}).get('state')
        if not isinstance(current, dict):
            lost += 1
            if lost >= 6:
                print('dfir-autonomous: the omo host no longer answers', file=sys.stderr, flush=True)
                return 1
            continue
        lost = 0
        lifecycle = current.get('lifecycle') or {}
        state, failure = lifecycle.get('state'), lifecycle.get('failure')
        quiet = (state in TERMINAL and lifecycle.get('persisted') is not False
                 and not lifecycle.get('restoring') and not current.get('isStreaming')
                 and not current.get('pendingMessageCount'))
        settled = settled + 1 if quiet else 0

    answer = final_answer(socket, ref)
    if answer.strip():
        print(answer.rstrip('\n'), flush=True)
    if state != 'done':
        detail = (failure or {}).get('message') or (failure or {}).get('reason') or state
        print(f'dfir-autonomous: omo session ended as {state}: {detail}', file=sys.stderr, flush=True)
        return 1
    return 0


if __name__ == '__main__':
    if len(sys.argv) != 4:
        sys.exit('usage: host-attempt.py SOCKET MISSION_FILE REF_FILE')
    sys.exit(main(*sys.argv[1:]))
