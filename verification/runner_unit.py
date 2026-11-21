"""Verification runner responsibility extracted without changing scenario semantics."""
import json
import re
import subprocess
import sys
import time
import runner as runtime

def run_unit(root, log):
    started = time.perf_counter()
    result = subprocess.run(['node', '--test', '--test-reporter=tap', *[str(p.relative_to(runtime.PROJECT)) for p in sorted((runtime.PROJECT / 'web').glob('*/tests/*.test.js'))]], cwd=runtime.PROJECT,
                            text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=30)
    elapsed = time.perf_counter() - started
    (root / 'unit.tap').write_text(result.stdout)
    log.write(result.stdout)
    log.flush()
    result.check_returncode()
    tests = re.search(r'^# tests (\d+)$', result.stdout, re.MULTILINE)
    assert tests and elapsed < 1, ('Unit suite must finish under one second', elapsed)
    count = int(tests.group(1))
    (root / 'unit.json').write_text(json.dumps({'passed': True, 'checks': count, 'elapsedSeconds': elapsed}, indent=2))
    tooling_count = 0
    for directory, top in [('scripts/tests', 'scripts/tests'), ('verification/tests', 'verification/tests'),
                           ('integrations/t3', 'integrations/t3')]:
        tooling = subprocess.run([sys.executable, '-m', 'unittest', 'discover', '-s', directory, '-t', top],
                                 cwd=runtime.PROJECT, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=120)
        log.write(tooling.stdout)
        tooling.check_returncode()
        tests = re.search(r'Ran (\d+) tests?', tooling.stdout)
        assert tests, tooling.stdout
        tooling_count += int(tests.group(1))
    (root / 'tooling.json').write_text(json.dumps({'passed': True, 'checks': tooling_count}, indent=2))
    return count + tooling_count
