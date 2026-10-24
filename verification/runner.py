"""Offline verification: isolated group bundles, ordered chains, bounded processes."""
import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
from datetime import datetime, timezone
import fcntl
import json
import platform
import plistlib
from pathlib import Path
import re
import shutil
import struct
import subprocess
import sys
import time
import uuid
import wave

PROJECT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PROJECT / 'scripts'))
from build_state import APP, digest, ensure_build, fingerprints
from groups import GROUPS, SERIAL_GROUPS, PARALLEL_PRIORITY, VISUAL_GROUPS
from evidence import environment_signature
from inputs import capture, inventory

WORKTREE = PROJECT


# shuffle visits two complete 91-video bags through a 0.5 s native poller.
# This outer hang guard is separate from each scenario's unchanged JS deadlines.
def run(*args, log=None, timeout=120):
    subprocess.run([str(arg) for arg in args], cwd=PROJECT, check=True,
                   stdout=log, stderr=subprocess.STDOUT, timeout=timeout)


def music_fixture(directory):
    directory.mkdir(parents=True)
    with wave.open(str(directory / 'personal.wav'), 'wb') as fixture:
        fixture.setnchannels(1)
        fixture.setsampwidth(2)
        fixture.setframerate(44100)
        fixture.writeframes(struct.pack('<h', 0) * 44100 * 3)
    (directory / 'invalid.mp3').write_text('invalid audio')


def validate_report(path, group, theme=None):
    data = json.loads(path.read_text())
    assert data['passed'] and data['checks'], (path, data)
    assert all(check['passed'] for check in data['checks']), (path, data)
    if group != 'native-audio':
        assert data['verification']['becameActive'] is False, (path, data)
        assert data['menuBar']['isVisible'] is False, (path, data)
        assert data['nativeAudio']['outputMuted'] is True, (path, data)
        assert data['nativeAudio']['outputGain'] == 0, (path, data)
    if group == 'core' and path.stem in ('controls', 'restore-controls', 'background'):
        assert data['menuBar']['text'] == data['expectedMenuBar'], (path, data)
        assert 'Quedan' in data['menuBar']['tooltip'] and 'Hoy' in data['menuBar']['tooltip'], (path, data)
    if group == 'stopwatch' and 'expectedMenuBar' in data:
        assert data['menuBar']['text'] == data['expectedMenuBar'], (path, data)
        assert data['notch']['clock'] == data['expectedClock'], (path, data)
        assert data['notch']['mode'] == 'stopwatch', (path, data)
    if group in VISUAL_GROUPS - {'appearance-choice', 'notch-snapshots'} and theme is not None:
        assert data['theme'] == theme, (path, data)
    if group.startswith('calendar'):
        assert data['calendarBackend'] == 'fake', (path, data)
    if group == 'music' and path.stem == 'music':
        probe = data['silenceAtSeven']
        assert probe['outputMuted'] is True and probe['outputGain'] == 0 and abs(probe['volume'] - .07) < .001, (path, probe)
    return len(data['checks'])


def run_unit(root, log):
    started = time.perf_counter()
    result = subprocess.run(['node', '--test', '--test-reporter=tap', 'tests/unit'], cwd=PROJECT,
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
    tooling = subprocess.run([sys.executable, '-m', 'unittest', 'discover', '-s', 'tests/tooling'],
                             cwd=PROJECT, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=30)
    log.write(tooling.stdout)
    tooling.check_returncode()
    tooling_tests = re.search(r'Ran (\d+) tests?', tooling.stdout)
    assert tooling_tests, tooling.stdout
    tooling_count = int(tooling_tests.group(1))
    (root / 'tooling.json').write_text(json.dumps({'passed': True, 'checks': tooling_count}, indent=2))
    return count + tooling_count


def isolated_bundle(root, group, source):
    app = root / 'Deep Work.app'
    shutil.copytree(source, app)
    info_path = app / 'Contents/Info.plist'
    info = plistlib.loads(info_path.read_bytes())
    info['CFBundleIdentifier'] = 'local.angel.deepwork.verify.' + uuid.uuid4().hex + '.' + group
    # AppKit can bring a regular bundle forward before didFinishLaunching sets .prohibited.
    info['LSBackgroundOnly'] = True
    info_path.write_bytes(plistlib.dumps(info))
    # Test copies only; the development-signed build remains untouched.
    run('codesign', '--force', '--sign', '-', app, log=subprocess.DEVNULL)
    run('codesign', '--verify', '--deep', '--strict', app, log=subprocess.DEVNULL)
    (root / 'isolation.json').write_text(json.dumps({
        'bundleID': info['CFBundleIdentifier'], 'stateRoot': str(root),
        'webDataStore': 'nonPersistent per WKWebView', 'ports': [],
        'statusItem': 'invisible', 'serialReason': SERIAL_GROUPS.get(group),
    }, indent=2))
    return app / 'Contents/MacOS/DeepWork'


def run_group(group, root, source):
    if group in SERIAL_GROUPS:
        (WORKTREE / 'build').mkdir(exist_ok=True)
        with (WORKTREE / 'build/.verification-serial.lock').open('w') as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            return verify_group(group, root, source)
    return verify_group(group, root, source)


def verify_group(group, root, source):
    root.mkdir(parents=True)
    started = time.perf_counter()
    result = {'passed': False, 'checks': 0, 'startedUTC': datetime.now(timezone.utc).isoformat()}
    try:
        with (root / 'group.log').open('w') as log:
            def execute(*args, timeout=120): run(*args, log=log, timeout=timeout)
            if group == 'unit':
                result['checks'] = run_unit(root, log)
            elif group == 'native-policy':
                binary = root / 'verify-native-policy'
                execute('xcrun', 'swiftc', '-O', '-target', platform.machine() + '-apple-macosx14.0',
                        PROJECT / 'native/App/RuntimeClock.swift',
                        PROJECT / 'native/Protocol/BridgeProtocol.swift', PROJECT / 'native/Calendar/CalendarSession.swift', PROJECT / 'native/Calendar/CalendarOccurrence.swift',
                        *sorted((PROJECT / 'native/YouTube').glob('*.swift')),
                        PROJECT / 'native/Verification/MemoryYouTubePlayer.swift', PROJECT / 'verification/native-policy.swift', '-o', binary)
                execute(binary, root / 'native-policy.json')
                report = json.loads((root / 'native-policy.json').read_text())
                assert report['passed'] and all(check['passed'] for check in report['checks']), report
                result['checks'] = len(report['checks'])
            elif group == 'native-audio':
                binary = root / 'verify-native-audio'
                execute('xcrun', 'swiftc', '-O', '-target', platform.machine() + '-apple-macosx14.0',
                        '-framework', 'AVFoundation', PROJECT / 'native/Protocol/BridgeProtocol.swift',
                        PROJECT / 'native/Audio/audio.swift', *sorted((PROJECT / 'native/YouTube').glob('*.swift')),
                        PROJECT / 'native/Playback/PlaybackCoordinator.swift', PROJECT / 'native/Verification/MemoryYouTubePlayer.swift',
                        PROJECT / 'verification/native-audio.swift', '-o', binary)
                execute(binary, root / 'native-audio')
                result['checks'] = validate_report(root / 'native-audio/native-audio-report.json', group)
            else:
                binary = isolated_bundle(root, group, source)
                if group == 'notch-snapshots':
                    execute(binary, '--notch-snapshots', root)
                    report = json.loads((root / 'notch-snapshots.json').read_text())
                    assert report['passed'] and report['verification']['becameActive'] is False, report
                    assert all((root / name).is_file() for name in report['files']), report
                    result['checks'] = len(report['checks'])
                    execute(sys.executable, PROJECT / 'verification/notch-updates.py',
                            '--output', root / 'updates', '--runner-snapshot')
                    updates = json.loads((root / 'updates/result.json').read_text())
                    assert updates['checks'] and all(updates['checks'].values()), updates
                    result['checks'] += len(updates['checks'])
                else:
                    if group == 'music': music_fixture(root / 'music')
                    for name, directory, theme in GROUPS[group]:
                        if name == 'music-restore': (root / 'music/personal.wav').unlink()
                        command = [binary, '--verify', PROJECT / 'verification' / (name + '.js'), root / directory]
                        if theme: command += ['--verify-theme', theme]
                        execute(*command, timeout=300 if name == 'youtube-shuffle' else 120)
                        result['checks'] += validate_report(root / directory / (name + '.json'), group, theme)
            result['passed'] = True
    except Exception as error:
        result['error'] = str(error)
    finally:
        result['elapsedSeconds'] = time.perf_counter() - started
        (root / 'result.json').write_text(json.dumps(result, indent=2) + '\n')
    print(f"{group}: {'OK' if result['passed'] else 'FALLO'} ({result['checks']} checks, {result['elapsedSeconds']:.2f} s); {root}", flush=True)
    return result


def execute_groups(selected, jobs, worker):
    results = {}
    # Measure the unit budget before this runner starts competing graphics/audio jobs.
    if 'unit' in selected:
        results['unit'] = worker('unit')
        if not results['unit']['passed']:
            return {group: results.get(group, {'passed': False, 'checks': 0,
                    'skipped': 'Unit gate failed', 'elapsedSeconds': 0}) for group in selected}
    # Serial groups never overlap any other group. Each restore chain is one job.
    parallel = [group for group in selected if group != 'unit' and group not in SERIAL_GROUPS]
    if jobs > 1:
        parallel.sort(key=lambda group: PARALLEL_PRIORITY.get(group, 5))
    with ThreadPoolExecutor(max_workers=jobs) as executor:
        pending = {executor.submit(worker, group): group for group in parallel}
        for future in as_completed(pending): results[pending[future]] = future.result()
    for group in selected:
        if group in SERIAL_GROUPS: results[group] = worker(group)
    return results


def main(args):
    global PROJECT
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
                  {'unit': 'Node tests/unit + Python tests/tooling', 'native-policy': 'Foundation policies',
                   'native-audio': 'AVAudioPlayer muted', 'notch-snapshots': 'offscreen snapshots'}[group]) +
                  (' [SERIE: ' + SERIAL_GROUPS[group] + ']' if group in SERIAL_GROUPS else ' [paralelo]'))
        return 0
    unknown = set(options.groups) - GROUPS.keys()
    if unknown: parser.error('Grupos desconocidos: ' + ', '.join(sorted(unknown)))
    if options.jobs < 1 or options.repeat < 1: parser.error('--jobs y --repeat deben ser positivos')
    selected = list(dict.fromkeys(options.groups)) if options.groups else list(GROUPS)
    (WORKTREE / 'build').mkdir(exist_ok=True)
    with (WORKTREE / 'build/.verification-run.lock').open('w') as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            print('Ya hay una verificación en curso. Espera su resultado antes de iniciar otra.', file=sys.stderr)
            return 1
        return verify(selected, options)


def verify(selected, options):
    global PROJECT
    started = time.perf_counter()
    root = PROJECT / 'verification/runtime' / (datetime.now(timezone.utc).strftime('%Y%m%d-%H%M%S-%f') + '-' + uuid.uuid4().hex[:8])
    root.mkdir(parents=True)
    print('Evidencias: ' + str(root), flush=True)
    frozen = root / 'inputs'
    captured = capture(WORKTREE, frozen)
    inputs = fingerprints(WORKTREE)
    if fingerprints(frozen) != inputs:
        raise RuntimeError('Las fuentes cambiaron antes de compilar; ejecuta de nuevo.')
    source = root / 'source.app'
    if any(group != 'unit' for group in selected):
        # Copy while holding the build lock: concurrent runs get a coherent snapshot.
        ensure_build(snapshot=source)
        for script in (PROJECT / 'web').rglob('*.js'): run('node', '--check', script)
        run('plutil', '-lint', source / 'Contents/Info.plist')
        run('codesign', '--verify', '--deep', '--strict', source)
        assert 'NSAppleEventsUsageDescription' not in plistlib.loads((source / 'Contents/Info.plist').read_bytes())
    if inputs != fingerprints(WORKTREE):
        raise RuntimeError('Las fuentes cambiaron durante la preparación de la build.')
    PROJECT = frozen
    attempts = []
    for attempt in range(1, options.repeat + 1):
        attempt_root = root if options.repeat == 1 else root / f'repeat-{attempt:03d}'
        results = execute_groups(selected, options.jobs, lambda group: run_group(group, attempt_root / group, source))
        attempts.append(results)
    passed = all(result['passed'] for results in attempts for result in results.values())
    snapshot_unchanged = captured == inventory(frozen)
    sources_unchanged = captured == inventory(WORKTREE) and inputs == fingerprints(WORKTREE)
    passed = passed and snapshot_unchanged
    counts = {group: sum(results[group]['checks'] for results in attempts) for group in selected}
    summary = {'environment': environment_signature(), 'passed': passed, 'groups': selected, 'jobs': options.jobs, 'repetitions': options.repeat,
               'sourcesUnchanged': sources_unchanged, 'sourceFingerprints': inputs,
               'snapshotUnchanged': snapshot_unchanged, 'inputSnapshot': str(frozen),
               'inputHashes': captured,
               'serialGroups': {group: SERIAL_GROUPS[group] for group in selected if group in SERIAL_GROUPS},
               'checksByGroup': counts, 'totalChecks': sum(counts.values()), 'attempts': attempts,
               'elapsedSeconds': time.perf_counter() - started}
    (root / 'summary.json').write_text(json.dumps(summary, indent=2) + '\n')
    if options.result_file:
        options.result_file.write_text(json.dumps({'summary': str(root / 'summary.json')}) + '\n')
    print(f"Comprobaciones funcionales: {summary['totalChecks']}; {summary['elapsedSeconds']:.2f} s; passed={passed}")
    print('Evidencias: ' + str(root))
    return 0 if passed else 1


if __name__ == '__main__':
    try:
        sys.exit(main(sys.argv[1:]))
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)
