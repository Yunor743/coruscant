"""Usage: python3 tests/dfir-drive.py [path/to/drive.py]"""
import importlib.util
import io
import os
from pathlib import Path
import sys
import tempfile
import threading
import time

source = Path(sys.argv[1]) if len(sys.argv) > 1 else (
    Path(__file__).resolve().parents[1] / 'hosts/forensic/home/root/drive.py')
spec = importlib.util.spec_from_file_location('drive', source)
drive = importlib.util.module_from_spec(spec)
spec.loader.exec_module(drive)

# A stand-in for `omo --mode rpc`: logs what it receives, plays one scenario.
FAKE = r'''
import json, sys
scenario, log = sys.argv[1], open(sys.argv[2], 'a')
def emit(**event):
    print(json.dumps(event), flush=True)
def life(state, **extra):
    emit(type='session_lifecycle', lifecycle={'state': state, 'persisted': True, 'restoring': False, **extra})
def say(text, **extra):
    emit(type='message_end', message={'role': 'assistant', 'content': [{'type': 'text', 'text': text}], **extra})
def read():
    line = sys.stdin.readline()
    if not line:
        sys.exit(0)
    log.write(line); log.flush()
    return json.loads(line)
read()                                       # the mission prompt
print('not json'); emit(type='response', id='mission', command='prompt', success=True)
life('running')
if scenario == 'steer':
    emit(type='ready-for-operator')
    message = read()                         # the operator's steer
    emit(type='queue_update', steering=[message['message']], followUp=[])
    say('interim'); life('done')             # done, but a message is queued
    emit(type='queue_update', steering=[], followUp=[]); life('running')
    say('final answer'); life('done')
elif scenario == 'children':
    say('started two tasks'); life('waiting_children')
    life('running'); say('both tasks returned'); life('done')
elif scenario == 'failed':
    say('', stopReason='error', errorMessage='The operation was aborted.')
    life('failed', failure={'reason': 'provider_error'})
elif scenario == 'dialog':
    emit(type='extension_ui_request', id='perm', method='select',
         title='Permission required: bash', options=['Allow once', 'Deny'])
    read()
    emit(type='extension_ui_request', id='ask', method='select', title='Which host?', options=['web01', 'db01'])
    read()
    say('ok'); life('done')
elif scenario == 'killed':
    sys.exit(75)                             # the supervisor stopped the attempt
read()                                       # stay until stdin is closed
'''


def run(scenario, operator_lines=(), after='mission'):
    """Returns (exit code, stdout, what the fake omo received)."""
    with tempfile.TemporaryDirectory() as directory:
        fake, log = Path(directory, 'fake.py'), Path(directory, 'log')
        fake.write_text(FAKE)
        log.touch()
        read_end, write_end = os.pipe()
        operator, writer = os.fdopen(read_end), os.fdopen(write_end, 'w')

        def type_when_ready():
            # Type only once omo got `after`, as an operator watching would.
            while after not in log.read_text():
                time.sleep(0.05)
            time.sleep(0.5)
            for line in operator_lines:
                writer.write(line + '\n')
                writer.flush()

        threading.Thread(target=type_when_ready, daemon=True).start()
        out = io.StringIO()
        code = drive.drive('the mission', [sys.executable, str(fake), scenario, str(log)],
                           operator=operator, out=out, patience=5, grace=0.3)
        return code, out.getvalue(), log.read_text()


code, out, log = run('steer', ['look at web01 first'])
assert (code, out) == (0, 'final answer\n'), (code, out)
assert '"type": "prompt", "message": "the mission"' in log and '"type": "steer", "message": "look at web01 first"' in log, log

code, out, _ = run('children')
assert (code, out) == (0, 'both tasks returned\n'), (code, out)

code, out, _ = run('failed')
assert (code, out) == (1, ''), (code, out)

code, out, log = run('dialog', ['2'], after='"perm"')
assert code == 0 and '"id": "perm", "value": "Allow once"' in log and '"id": "ask", "value": "db01"' in log, (code, log)

code, out, _ = run('killed')
assert (code, out) == (75, ''), (code, out)
print('PASS: steer relay, queued message, waiting children, failure, dialogs, supervisor stop')
