"""Run as root inside a test VM: python3 dfir-supervise.py /path/to/supervise.py."""
import importlib.util
from pathlib import Path
import sys
import tempfile
import os
import signal
import threading

spec = importlib.util.spec_from_file_location('guard', sys.argv[1])
guard = importlib.util.module_from_spec(spec)
spec.loader.exec_module(guard)
with tempfile.TemporaryDirectory() as directory:
    root = Path(directory)
    (root / 'analysis').mkdir()
    before = guard.checkpoint(root)
    (root / 'analysis/noisy.log').write_text('not a checkpoint')
    assert guard.checkpoint(root) == before
    case = root / 'analysis/CASE.md'
    case.write_text('verified fact with source')
    changed = guard.checkpoint(root)
    assert changed != before
    case.touch()
    assert guard.checkpoint(root) == changed
    assert guard.supervise([sys.executable, '-c', 'pass'], root, 2, .1) == 0
    assert guard.supervise([sys.executable, '-c', 'raise SystemExit(7)'], root, 2, .1) == 7
    code = ('import subprocess,time; from pathlib import Path; '
            'p=subprocess.Popen(["sleep","100"],start_new_session=True); '
            'Path("child.pid").write_text(str(p.pid)); time.sleep(100)')
    assert guard.supervise([sys.executable, '-c', code], root, 2, .1) == 75
    assert not Path('/proc/' + (root / 'child.pid').read_text()).exists()
    assert guard.supervise([sys.executable, '-c', code.replace('time.sleep(100)', '')], root, 2, .1) == 0
    assert not Path('/proc/' + (root / 'child.pid').read_text()).exists()
    code = ('import time; from pathlib import Path; '
            '[(time.sleep(.4),Path("analysis/CASE.md").write_text(str(i))) '
            'for i in range(6)]')
    assert guard.supervise([sys.executable, '-c', code], root, 1, .1) == 0
    timer = threading.Timer(.5, lambda: os.kill(os.getpid(), signal.SIGTERM))
    timer.start()
    assert guard.supervise([sys.executable, '-c', 'import time; time.sleep(100)'], root, 10, .1) == 143
    timer.join()
print('PASS: content progress, ignored chatter/touch, stall cleanup, active progress')
