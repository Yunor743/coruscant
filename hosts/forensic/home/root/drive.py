"""Run one omo mission over its RPC mode, relaying the operator's messages.

    drive.py MISSION -- COMMAND...     (COMMAND ends up running `omo --mode rpc`)

`omo -p` takes a mission and nothing else until it exits. In RPC mode the
same session reads JSON commands on stdin, so a line typed in the terminal
during the run can be handed to the analyst: it is sent as a `steer` and
reaches it at its next step (after the tool call in flight), like a message
typed in omo's own interface.

Print mode's contract is kept: the final answer alone on stdout, exit 0 when
the session ends `done`, non-zero when it failed. The end is the session's
lifecycle state rather than the end of a turn, so a session still waiting on
delegated tasks (`waiting_children`) is not finished.
"""
import json
import queue
import signal
import subprocess
import sys
import threading
import time

TERMINAL = ('done', 'failed', 'cancelled')
# A question nobody answers must not stall an unattended run.
DIALOG_PATIENCE = 120
# `done` can be followed at once by a wake-up (queued message, task result).
SETTLE_GRACE = 2


def note(text):
    print(f'dfir-autonomous: {text}', file=sys.stderr, flush=True)


def text_of(message):
    content = message.get('content')
    if isinstance(content, str):
        return content
    return ''.join(p.get('text', '') for p in content or []
                   if isinstance(p, dict) and p.get('type') == 'text')


def pump(stream, events, kind):
    for line in stream:
        events.put((kind, line))
    events.put((kind, None))


def drive(mission, command, operator=sys.stdin, out=sys.stdout,
          patience=DIALOG_PATIENCE, grace=SETTLE_GRACE):
    child = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
    # Ctrl-C reaches the whole foreground process group: the supervisor stops
    # the analyst and reports 130, which is passed on below.
    signal.signal(signal.SIGINT, lambda *_: None)

    def send(command):
        try:
            child.stdin.write(json.dumps(command) + '\n')
            child.stdin.flush()
        except (OSError, ValueError):
            pass

    events = queue.Queue()
    threading.Thread(target=pump, args=(child.stdout, events, 'omo'), daemon=True).start()
    if operator is not None:
        threading.Thread(target=pump, args=(operator, events, 'operator'), daemon=True).start()
        note('type a message and press Enter to send it to the analyst '
             '(it reads it at its next step); Ctrl-C stops the run')
    send({'id': 'mission', 'type': 'prompt', 'message': mission})

    state, failure, answer, error = None, None, '', None
    settled_at = None   # when a terminal state was last observed
    dialog = None       # (request, deadline) of the question shown to the operator
    queued = False      # operator messages not yet delivered
    while True:
        if dialog and time.monotonic() >= dialog[1]:
            send({'type': 'extension_ui_response', 'id': dialog[0]['id'], 'cancelled': True})
            note('no answer, question dismissed')
            dialog = None
        if settled_at is not None and not queued and time.monotonic() - settled_at >= grace:
            break
        try:
            kind, line = events.get(timeout=0.5)
        except queue.Empty:
            continue
        if kind == 'operator':
            text = (line or '').strip()
            if not text:
                continue
            if dialog:
                request, _ = dialog
                reply = {'type': 'extension_ui_response', 'id': request['id']}
                if request.get('method') == 'confirm':
                    reply['confirmed'] = text.lower() in ('y', 'yes', 'o', 'oui', 'true', '1')
                else:
                    options = request.get('options') or []
                    reply['value'] = options[int(text) - 1] if text.isdigit() and 0 < int(text) <= len(options) else text
                send(reply)
                dialog = None
            else:
                send({'type': 'steer', 'message': text})
                queued, settled_at = True, None
                note('message sent, the analyst reads it at its next step')
            continue
        if line is None:
            break   # omo is gone (finished by itself, stopped by the supervisor...)
        try:
            event = json.loads(line)
        except ValueError:
            continue
        if not isinstance(event, dict):
            continue
        kind = event.get('type')
        if kind == 'response' and not event.get('success', True):
            if event.get('id') == 'mission':
                error = str(event.get('error') or 'prompt refused')
                break
            note(f"omo refused {event.get('command')}: {event.get('error')}")
        elif kind == 'session_lifecycle':
            lifecycle = event.get('lifecycle') or {}
            if lifecycle.get('restoring') or lifecycle.get('persisted') is False:
                continue
            state, failure = lifecycle.get('state'), lifecycle.get('failure')
            settled_at = time.monotonic() if state in TERMINAL else None
        elif kind == 'queue_update':
            queued = bool(event.get('steering') or event.get('followUp'))
            if queued:
                settled_at = None
        elif kind == 'agent_start':
            settled_at = None
        elif kind == 'message_end':
            message = event.get('message') or {}
            if message.get('role') == 'assistant':
                if text_of(message).strip():
                    answer = text_of(message)
                error = message.get('errorMessage') if message.get('stopReason') == 'error' else None
        elif kind == 'extension_ui_request':
            method = event.get('method')
            title = str(event.get('title') or '')
            if method in ('select', 'confirm', 'input', 'editor', 'question'):
                options = event.get('options') or []
                if method == 'select' and title.startswith('Permission required') and options:
                    # Unattended analyst in a disposable VM: same as print mode.
                    allow = next((o for o in options if str(o).lower().startswith('allow')), options[0])
                    send({'type': 'extension_ui_response', 'id': event.get('id'), 'value': allow})
                elif operator is None:
                    send({'type': 'extension_ui_response', 'id': event.get('id'), 'cancelled': True})
                else:
                    note('the analyst asks: ' + ' '.join((title + ' ' + str(event.get('message') or '')).split()))
                    for index, option in enumerate(options, 1):
                        note(f'  {index}. {option}')
                    note(f'type your answer and press Enter ({patience}s, then it is dismissed)')
                    dialog = (event, time.monotonic() + patience)

    finished = settled_at is not None
    try:
        child.stdin.close()   # omo exits on end of input
    except OSError:
        pass
    try:
        code = child.wait(timeout=30)
    except subprocess.TimeoutExpired:
        child.terminate()
        code = child.wait()
    if not finished:
        # Stopped from outside (supervisor's 75, operator's 130) or crashed.
        if error:
            note(f'omo: {error}')
        return code or 1
    if answer.strip():
        print(answer.rstrip('\n'), file=out, flush=True)
    if state != 'done' or error:
        detail = error or (failure or {}).get('message') or (failure or {}).get('reason') or state
        note(f'omo session ended as {state}: {detail}')
        return 1
    return 0


if __name__ == '__main__':
    if '--' not in sys.argv[2:]:
        sys.exit('usage: drive.py MISSION -- COMMAND...')
    sys.exit(drive(sys.argv[1], sys.argv[sys.argv.index('--', 2) + 1:]))
