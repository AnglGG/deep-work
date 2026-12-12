"""Verification runner responsibility extracted without changing scenario semantics."""
from datetime import datetime, timezone
import argparse
import fcntl
import json
import plistlib
from pathlib import Path
import sys
import time
import uuid
from groups import GROUPS, SERIAL_GROUPS
from build_state import ensure_build, fingerprints
from evidence import environment_signature
from inputs import capture, inventory, production_scripts
from swift_contracts import TEST_GROUPS
import bundles
import retention
import runner as runtime

def main(args):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--result-file', type=Path, help='Write the completed summary location for check')
    parser.add_argument('groups', nargs='*')
    parser.add_argument('--jobs', type=int, default=2, help='Independent groups in parallel (default: 2; serial groups run alone)')
    parser.add_argument('--repeat', type=int, default=1, help='Directed repetitions; every attempt is reported, no retries')
    parser.add_argument('--list', action='store_true')
    options = parser.parse_args(args)
    if options.list:
        for group, chain in GROUPS.items():
            print(group + ': ' + (', '.join(dict.fromkeys(name for name, _, _ in chain)) or
                  {'unit': 'Node web/*/tests + Python scripts/tests y verification/tests', 'swift-session': 'Swift rules, local AppKit events, snapshots, restore', 'native-policy': 'Foundation policies',
                   'native-audio': 'AVAudioPlayer muted', 'notch-snapshots': 'offscreen snapshots'}.get(group, 'Declared Swift module harness')) +
                  (' [SERIE: ' + SERIAL_GROUPS[group] + ']' if group in SERIAL_GROUPS else ' [paralelo]'))
        return 0
    if not __debug__:
        parser.error('La verificación requiere Python sin -O ni PYTHONOPTIMIZE')
    unknown = set(options.groups) - GROUPS.keys()
    if unknown: parser.error('Grupos desconocidos: ' + ', '.join(sorted(unknown)))
    if options.jobs < 1 or options.repeat < 1: parser.error('--jobs y --repeat deben ser positivos')
    selected = list(dict.fromkeys(options.groups)) if options.groups else list(GROUPS)
    (runtime.WORKTREE / 'build').mkdir(exist_ok=True)
    with (runtime.WORKTREE / 'build/.verification-run.lock').open('w') as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            print('Ya hay una verificación en curso. Espera su resultado antes de iniciar otra.', file=sys.stderr)
            return 1
        return verify(selected, options)


def verify(selected, options):
    started = time.perf_counter()
    root = runtime.PROJECT / 'verification/runtime' / (datetime.now(timezone.utc).strftime('%Y%m%d-%H%M%S-%f') + '-' + uuid.uuid4().hex[:8])
    root.mkdir(parents=True)
    publish_summary(root, dict(pending=True, passed=False, groups=selected))
    print('Evidencias: ' + str(root), flush=True)
    frozen = root / 'inputs'
    captured = capture(runtime.WORKTREE, frozen)
    inputs = fingerprints(runtime.WORKTREE)
    if fingerprints(frozen) != inputs:
        raise RuntimeError('Las fuentes cambiaron antes de compilar; ejecuta de nuevo.')
    # The product copy every group starts from: one fixed path, removed with its registration when the run ends.
    source = bundles.bundle_path('source.app')
    try:
        return run_groups(selected, options, started, root, frozen, captured, inputs, source)
    finally:
        bundles.discard(bundles.APPS)
        # Still under the run lock: older runs keep their summaries and cited evidence only.
        retention.prune_safely(root.parent, current=root)


def publish_summary(root, report):
    draft = root / 'summary.tmp'
    draft.write_text(json.dumps(report, indent=2) + '\n')
    draft.replace(root / 'summary.json')


def run_groups(selected, options, started, root, frozen, captured, inputs, source):
    # On a crash (even during the build) this replaces prior proof for these inputs.
    environment = environment_signature()
    publish_summary(root, dict(pending=True, passed=False, groups=selected, inputHashes=captured,
                               environment=environment, repetitions=options.repeat, attempts=[]))
    if any(group != 'unit' and group not in TEST_GROUPS for group in selected):
        # Copy while holding the build lock: concurrent runs get a coherent snapshot.
        ensure_build(snapshot=source, legacy_reference=True)
        for script in production_scripts(runtime.PROJECT): runtime.run('node', '--check', script)
        runtime.run('plutil', '-lint', source / 'Contents/Info.plist')
        runtime.run('codesign', '--verify', '--deep', '--strict', source)
        assert 'NSAppleEventsUsageDescription' not in plistlib.loads((source / 'Contents/Info.plist').read_bytes())
    if inputs != fingerprints(runtime.WORKTREE):
        raise RuntimeError('Las fuentes cambiaron durante la preparación de la build.')
    runtime.PROJECT = frozen
    attempts = []
    for attempt in range(1, options.repeat + 1):
        attempt_root = root if options.repeat == 1 else root / f'repeat-{attempt:03d}'
        results = runtime.execute_groups(selected, options.jobs, lambda group: runtime.run_group(group, attempt_root / group, source))
        attempts.append(results)
    passed = all(result['passed'] for results in attempts for result in results.values())
    snapshot_unchanged = captured == inventory(frozen)
    sources_unchanged = captured == inventory(runtime.WORKTREE) and inputs == fingerprints(runtime.WORKTREE)
    passed = passed and snapshot_unchanged
    counts = {group: sum(results[group]['checks'] for results in attempts) for group in selected}
    summary = {'environment': environment_signature(), 'passed': passed, 'groups': selected, 'jobs': options.jobs, 'repetitions': options.repeat,
               'sourcesUnchanged': sources_unchanged, 'sourceFingerprints': inputs,
               'snapshotUnchanged': snapshot_unchanged, 'inputSnapshot': str(frozen),
               'inputHashes': captured,
               'serialGroups': {group: SERIAL_GROUPS[group] for group in selected if group in SERIAL_GROUPS},
               'checksByGroup': counts, 'totalChecks': sum(counts.values()), 'attempts': attempts,
               'elapsedSeconds': time.perf_counter() - started}
    if summary['environment'] != environment:
        raise RuntimeError('El entorno cambió durante la verificación')
    publish_summary(root, summary)
    if options.result_file:
        options.result_file.write_text(json.dumps({'summary': str(root / 'summary.json')}) + '\n')
    print(f"Comprobaciones funcionales: {summary['totalChecks']}; {summary['elapsedSeconds']:.2f} s; passed={passed}")
    print('Evidencias: ' + str(root))
    return 0 if passed else 1
