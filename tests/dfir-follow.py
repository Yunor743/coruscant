"""Usage: python3 tests/dfir-follow.py [path/to/follow.py]"""
import importlib.util
import io
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import time

source = Path(sys.argv[1]) if len(sys.argv) > 1 else (
    Path(__file__).resolve().parents[1] / 'hosts/forensic/home/root/follow.py')
spec = importlib.util.spec_from_file_location('follow', source)
follow = importlib.util.module_from_spec(spec)
spec.loader.exec_module(follow)


def record(role, content, **extra):
    return {'type': 'message', 'timestamp': '2026-12-18T02:52:21.927Z',
            'message': {'role': role, 'content': content, **extra}}


ROWS = [
    {'type': 'session', 'id': '01a28710-7ce4', 'timestamp': '2026-12-18T02:52:14.436Z', 'cwd': '/shared'},
    {'type': 'custom', 'customType': 'session-lifecycle', 'data': {'state': 'running'}},
    record('user', [{'type': 'text', 'text': 'Investigate   the\ncase'}]),
    record('assistant', [
        {'type': 'thinking', 'thinking': 'start with the workflow skill'},
        {'type': 'text', 'text': 'Reading the skill first.'},
        {'type': 'toolCall', 'name': 'bash', 'arguments': {'command': 'ls -la\n/shared', 'timeout': 5}},
        {'type': 'toolCall', 'name': 'read', 'arguments': {'path': '/shared/CASE.md'}},
    ], usage={'totalTokens': 16825}),
    record('toolResult', [{'type': 'text', 'text': 'a\nb\nc'}], toolName='bash', isError=False,
           details={'status': 'completed'}),
    record('toolResult', [{'type': 'text', 'text': '(no output)'}], toolName='bash', isError=False,
           details={'status': 'killed'}),
    record('toolResult', [{'type': 'text', 'text': 'ENOENT: no such file'}], toolName='read', isError=True),
    record('toolResult', [{'type': 'text', 'text': 'detached with ID: bash_2'}], toolName='bash', isError=False,
           details={'status': 'running'}),
]

with tempfile.TemporaryDirectory() as directory:
    root = Path(directory)
    path = root / '--shared--' / '2026-12-18T02-52-14-436Z_01a28710-7ce4-7706.jsonl'
    path.parent.mkdir()
    lines = [json.dumps(row) + '\n' for row in ROWS]

    out = io.StringIO()
    feed = follow.Feed(out, color=False)
    feed.track(path)
    # A record still being written must wait for its newline, then appear once.
    path.write_text(''.join(lines[:3]) + lines[3][:40])
    feed.drain()
    assert 'mission: Investigate the case' in out.getvalue()
    assert 'Reading the skill' not in out.getvalue()
    with path.open('a') as stream:
        stream.write(lines[3][40:] + ''.join(lines[4:]) + 'not json\n')
    feed.drain()
    feed.drain()
    text = out.getvalue()
    expected = [
        '[omo 02:52:14] session 01a28710 started in /shared',
        '[omo 02:52:21] mission: Investigate the case',
        '[omo 02:52:21] … start with the workflow skill',
        '[omo 02:52:21] » Reading the skill first.',
        '[omo 02:52:21] ▸ bash  ls -la /shared  [ctx 16.8k]',
        '[omo 02:52:21] ▸ read  /shared/CASE.md',
        '[omo 02:52:21] ✓ bash  3 lines, 5 chars',
        '[omo 02:52:21] ✗ bash (killed)  (no output)',
        '[omo 02:52:21] ✗ read (error)  ENOENT: no such file',
        '[omo 02:52:21] ⧖ bash (still running in background)  detached with ID: bash_2',
    ]
    assert text.splitlines() == expected, text

    # CLI: a file is printed and the command exits; --new ignores what exists,
    # follows what appears, and flushes on SIGTERM.
    done = subprocess.run([sys.executable, str(source), str(path)], capture_output=True, text=True, check=True)
    assert done.stdout.splitlines() == expected and done.stderr == ''
    sessions = root / 'agent/sessions'
    sessions.mkdir(parents=True)
    child = subprocess.Popen([sys.executable, str(source), '--new', '--stderr', '--interval', '0.05', str(sessions)],
                             stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    time.sleep(0.5)
    second = sessions / '--shared--/2026-12-18T03-00-00-000Z_0bbbbbbb-1111-222222.jsonl'
    second.parent.mkdir()
    second.write_text(lines[2])
    time.sleep(0.5)
    # A delegated task's transcript lives outside sessions/, under projects/.
    task = root / 'agent/projects/p1/senpi-task/children/st_0a1b2c3d/sessions/st_0a1b2c3d/t_0ccccccc.jsonl'
    task.parent.mkdir(parents=True)
    task.write_text(lines[2])
    time.sleep(0.5)
    child.terminate()
    stdout, stderr = child.communicate(timeout=10)
    assert child.returncode == 0 and stdout == '', (child.returncode, stdout)
    assert stderr.splitlines() == ['[omo 02:52:21] mission: Investigate the case',
                                   '[omo 02:52:21 st_0a1b2c3d] mission: Investigate the case'], stderr
print('PASS: rendering, partial lines, file mode, --new follow, task children, flush on stop')
