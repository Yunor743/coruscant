"""Validate fallback report provenance and inert Typst rendering."""
import importlib.util
from pathlib import Path
import tempfile

spec = importlib.util.spec_from_file_location('report', Path(__file__).resolve().parents[1] /
    'hosts/forensic/home/root/report-snapshot.py')
report = importlib.util.module_from_spec(spec)
spec.loader.exec_module(report)
with tempfile.TemporaryDirectory() as directory:
    case = Path(directory)
    (case / 'analysis/work/mine').mkdir(parents=True)
    (case / 'analysis/CASE.md').write_text('known case')
    (case / 'analysis/work/mine/usb.txt').write_text('a' * 10000)
    packet = report.evidence_packet(case)
    assert packet[0]['excerpt'] == 'known case'
    assert packet[1]['truncated'] and len(packet[1]['excerpt']) == 2000
    result = {'title': 'Case', 'summary': '#read("/secret")', 'findings': [
        {'title': 'Observation', 'observation': 'fact', 'interpretation': 'uncertain',
         'confidence': 'low', 'sources': ['analysis/CASE.md']}],
        'limitations': ['incomplete'], 'next_steps': ['verify']}
    assert report.validate(result, packet) == result
    typst = report.render(result, packet)
    assert '#text("#read(\\"/secret\\")")' in typst
    assert 'INVESTIGATION NON TERMINÉE' in typst
    result['findings'][0]['sources'] = ['invented.txt']
    try:
        report.validate(result, packet)
    except ValueError:
        pass
    else:
        raise AssertionError('Unknown source accepted')
print('PASS: bounded evidence, provenance, explicit incomplete status, escaped text')
