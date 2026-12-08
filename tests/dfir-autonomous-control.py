"""Test completion/retry semantics of a built dfir-autonomous shell script.

Usage: python3 tests/dfir-autonomous-control.py /nix/store/.../bin/dfir-autonomous
"""
from pathlib import Path
import subprocess
import sys
import re

script = Path(sys.argv[1]).read_text()
function = script[script.index('run_with_resume() {'):script.index('long_tools_rule=')]
# Replace the process supervisor with a controllable attempt for these shell
# retry tests. The supervisor's process containment is tested separately in VM.
function = re.sub(r'CORUSCANT_PROGRESS_TIMEOUT="\$progress_timeout" .*? omo -p "\$mission"',
                  'omo -p "$mission"', function)
cases = [
    ('no PDF despite exit 0', 'omo() { return 0; }; report_done() { return 1; }', 1, 1, 4),
    ('successful report', 'omo() { return 0; }; report_done() { return 0; }', 1, 0, 1),
    ('failed run with partial PDF', 'omo() { return 7; }; report_done() { return 0; }', 1, 7, 4),
    ('custom mission without PDF', 'omo() { return 0; }; report_done() { return 1; }', 0, 0, 1),
    ('recovery', 'omo() { [ "$calls" -gt 0 ]; }; report_done() { [ "$calls" -gt 1 ]; }', 1, 0, 2),
    ('operator stop', 'omo() { return 143; }; report_done() { return 1; }', 1, 143, 1),
    ('stagnation recovery', 'omo() { if [ "$calls" -eq 0 ]; then return 75; fi; [[ "$2" == *"Work sequentially"* ]]; }; report_done() { [ "$calls" -gt 1 ]; }', 1, 0, 2),
]
for name, mocks, require_report, expected, count in cases:
    code = ('set -u\nmax_resumes=3; calls=0\n'
            'save_logs() { calls=$((calls+1)); }\n' + mocks + '\n' + function +
            f'\nrun_with_resume initial resume {require_report}\nrc=$?\n'
            f'[ "$rc" -eq {expected} ] && [ "$calls" -eq {count} ]')
    result = subprocess.run(['bash', '-c', code], capture_output=True, text=True)
    if result.returncode:
        raise SystemExit(name + ': FAILED\n' + result.stderr)
    print(name + ': passed')

# A successful fallback PDF is still an incomplete investigation. It must not
# turn the failed analyst exit into success or run after an operator stop.
fallback_function = re.sub(r'\S+/bin/python3 \S+-report-snapshot\.py',
                           'partial_report', function)
for status, required, expected_calls in [(7, 1, 1), (143, 1, 0), (7, 0, 0)]:
    code = ('set -u\nmax_resumes=0; user_omo_config=0; partial=0\n'
            'save_logs() { :; }; report_done() { return 1; }\n'
            'partial_report() { partial=$((partial+1)); return 0; }\n'
            f'omo() {{ return {status}; }}\n' + fallback_function +
            f'\nrun_with_resume initial resume {required}\nrc=$?\n'
            f'[ "$rc" -eq {status} ] && [ "$partial" -eq {expected_calls} ]')
    result = subprocess.run(['bash', '-c', code], capture_output=True, text=True)
    assert result.returncode == 0, result.stderr
print('fallback preserves failure and respects operator stops/custom missions: passed')
