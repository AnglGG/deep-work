"""Verification runner responsibility extracted without changing scenario semantics."""
import json
import os
import re
import subprocess
import sys
import time


def count_tests(output, *, node=False):
    if node:
        results = dict(re.findall(r'^# (tests|pass) (\d+)$', output, re.MULTILINE))
        count = int(results.get('tests', 0))
        if count and count == int(results.get('pass', 0)):
            return count
    else:
        match = re.search(r'^Ran (\d+) tests? in .*?s\s+OK\s*\Z', output, re.MULTILINE)
        if match and int(match.group(1)):
            return int(match.group(1))
    raise ValueError('Suite vacía, incompleta o con pruebas omitidas. Revisa group.log.')


def run_unit(root, log):
    import runner as runtime
    started = time.perf_counter()
    result = subprocess.run(['node', '--test', '--test-reporter=tap', *[str(p.relative_to(runtime.PROJECT)) for p in sorted((runtime.PROJECT / 'web').glob('*/tests/*.test.js'))]], cwd=runtime.PROJECT,
                            text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=30)
    elapsed = time.perf_counter() - started
    (root / 'unit.tap').write_text(result.stdout)
    log.write(result.stdout)
    log.flush()
    result.check_returncode()
    count = count_tests(result.stdout, node=True)
    # One second on the Mac; a hosted CI runner is slower and sets DEEPWORK_UNIT_BUDGET_SECONDS (release.yml).
    budget = float(os.environ.get('DEEPWORK_UNIT_BUDGET_SECONDS', '1'))
    assert elapsed < budget, (f'Unit suite must finish under {budget:g} s', elapsed)
    (root / 'unit.json').write_text(json.dumps({'passed': True, 'checks': count, 'elapsedSeconds': elapsed}, indent=2))
    tooling_count = 0
    for directory, top in [('scripts/tests', 'scripts/tests'), ('verification/tests', 'verification/tests'),
                           ('integrations/t3', 'integrations/t3')]:
        tooling = subprocess.run([sys.executable, '-m', 'unittest', 'discover', '-s', directory, '-t', top],
                                 cwd=runtime.PROJECT, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=120)
        log.write(tooling.stdout)
        tooling.check_returncode()
        tooling_count += count_tests(tooling.stdout)
    (root / 'tooling.json').write_text(json.dumps({'passed': True, 'checks': tooling_count}, indent=2))
    return count + tooling_count
