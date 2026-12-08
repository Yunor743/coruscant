"""Transcript loop detection, independent of systemd or the model server."""
import importlib.util
import json
from pathlib import Path
import tempfile

spec = importlib.util.spec_from_file_location(
    'supervise', Path(__file__).resolve().parents[1] /
    'hosts/forensic/home/root/supervise.py')
guard = importlib.util.module_from_spec(spec)
spec.loader.exec_module(guard)


def action(code, summary='description', name='eval'):
    return json.dumps({'message': {'role': 'assistant', 'content': [
        {'type': 'toolCall', 'name': name,
         'arguments': {'code': code, 'summary': summary}}]}}) + '\n'


with tempfile.TemporaryDirectory() as directory:
    transcript = Path(directory) / 'session.jsonl'
    transcript.write_text(action('broken') * 3)
    assert not guard.repeated_calls([transcript])
    transcript.write_text(''.join(action('broken', str(i)) for i in range(4)))
    assert guard.repeated_calls([transcript])
    transcript.write_text(''.join(action(str(i)) for i in range(10)))
    assert not guard.repeated_calls([transcript])
    transcript.write_text(action('job', name='wait') * 10)
    assert not guard.repeated_calls([transcript])
    transcript.write_text(action('broken') * 3 + '{"partial')
    assert not guard.repeated_calls([transcript])
print('PASS: identical actions detected; changed actions, waits and partial writes tolerated')
