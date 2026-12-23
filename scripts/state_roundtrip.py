"""state.json round trip between two builds: N (a git ref, default main) and N+1 (this tree).

Builds each tree's Infrastructure (and its dependencies) and the probe in scripts/state_probe, then
passes one state.json back and forth: N writes, N+1 reads and writes, N reads and writes, N+1 reads.
Last, a document from a future incompatible schema (version 2, readableBy 2): N+1 must refuse it
explicitly and leave it byte for byte. Prints a JSON report; exit 1 on any failure.

Usage: python3 scripts/state_roundtrip.py [--base main] [--work DIR]
"""
import argparse
import json
from pathlib import Path
import subprocess
import sys
import tempfile

PROJECT = Path(__file__).resolve().parents[1]
SEED = {'version': 1, 'settings': {'minutes': 30, 'unknown': {'x': [True, None, 2]}},
        'sessions': [{'id': 'old', 'elapsedMs': 1200, 'oldField': 'retained'}], 'active': None, 'unknownRoot': 42}
FUTURE = '{"version":2,"readableBy":2,"settings":{"minutes":50},"sessions":[],"active":null}'


def tools(tree):
    """The compiler tools of that tree, not of this one: each version is built as it was."""
    sys.path.insert(0, str(tree / 'scripts'))
    known = sys.modules.pop('swift_targets', None)
    try:
        import swift_targets
        return swift_targets
    finally:
        sys.path.pop(0)
        sys.modules.pop('swift_targets', None)
        if known: sys.modules['swift_targets'] = known


def libraries(tree, module='Infrastructure'):
    """Where that tree left the module compiled (as libraries, like the checks), and the names to link."""
    swift = tools(tree)
    return swift.build_modules(tree, [module]), swift.ordered(swift.load(tree), [module])


def build_probe(tree, output):
    folder, names = libraries(tree)
    output.mkdir(parents=True, exist_ok=True)
    probe = output / 'state-probe'
    subprocess.run(['xcrun', 'swiftc', '-O', '-I', str(folder), '-L', str(folder), *('-l' + name for name in names),
                    '-Xlinker', '-rpath', '-Xlinker', str(folder), str(PROJECT / 'scripts/state_probe/main.swift'),
                    '-o', str(probe)], check=True)
    return probe


def run(probe, directory, *action):
    output = subprocess.run([str(probe), str(directory), *action], capture_output=True, text=True, check=True).stdout
    return json.loads(output)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--base', default='main')
    parser.add_argument('--work', type=Path)
    args = parser.parse_args()
    work = args.work or Path(tempfile.mkdtemp(prefix='state-roundtrip-'))
    old_tree = work / 'n-source'
    old_tree.mkdir(parents=True, exist_ok=True)
    archive = subprocess.run(['git', '-C', str(PROJECT), 'archive', args.base], capture_output=True, check=True).stdout
    subprocess.run(['tar', '-x', '-C', str(old_tree)], input=archive, check=True)
    old = build_probe(old_tree, work / 'n-build')
    new = build_probe(PROJECT, work / 'n1-build')
    state = work / 'state'
    state.mkdir(exist_ok=True)
    (state / 'state.json').write_text(json.dumps(SEED))
    steps, failures, written = [], [], ['old']

    def step(name, probe, expect_minutes, *action):
        result, before = run(probe, state, *action), steps[-1]['result'] if steps else None
        if action[0] == 'write': written.append('s' + action[1])
        document = json.loads((state / 'state.json').read_text())
        steps.append({'step': name, 'result': result, 'version': document.get('version'), 'readableBy': document.get('readableBy')})
        if not (result.get('ok') and result.get('minutes') == expect_minutes and result.get('sessions') == written and not result.get('active')
                # A reading is the other version's writing, value by value: every plan, setting and session.
                and (action[0] == 'write' or result == before) and all(f'"día/{n[1:]}"'.replace('/', '\\/') in result['settings'] for n in written[1:])
                and document.get('unknownRoot') == 42 and [session.get('oldField') for session in document['sessions'] if session['id'] == 'old'] == ['retained']):
            failures.append(name)

    step('N writes', old, 31, 'write', '31')
    step('N+1 reads N', new, 31, 'read')
    step('N+1 writes', new, 32, 'write', '32')
    step('N reads N+1', old, 32, 'read')
    step('N writes over N+1', old, 33, 'write', '33')
    step('N+1 reads it again', new, 33, 'read')
    (state / 'state.json').write_text(FUTURE)
    refused = run(new, state, 'write', '51')
    untouched = (state / 'state.json').read_text() == FUTURE
    steps.append({'step': 'N+1 meets an incompatible newer schema', 'result': refused, 'fileUnchanged': untouched})
    if refused.get('ok') or 'más nueva' not in refused.get('error', '') or not untouched: failures.append('refusal')
    print(json.dumps({'base': args.base, 'work': str(work), 'steps': steps, 'passed': not failures, 'failures': failures},
                     ensure_ascii=False, indent=2))
    return 1 if failures else 0


if __name__ == '__main__':
    sys.exit(main())
