"""Verification runner responsibility extracted without changing scenario semantics."""
from datetime import datetime, timezone
import fcntl
import json
import platform
import sys
import time
from groups import GROUPS, SERIAL_GROUPS
from scenarios import scenario_path
from swift_contracts import TEST_GROUPS
import bundles
import runner as runtime

def run_group(group, root, source):
    if group in SERIAL_GROUPS:
        (runtime.WORKTREE / 'build').mkdir(exist_ok=True)
        with (runtime.WORKTREE / 'build/.verification-serial.lock').open('w') as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            return verify_group(group, root, source)
    return verify_group(group, root, source)


def verify_group(group, root, source):
    root.mkdir(parents=True)
    started = time.perf_counter()
    result = {'passed': False, 'checks': 0, 'startedUTC': datetime.now(timezone.utc).isoformat()}
    try:
        with (root / 'group.log').open('w') as log:
            def execute(*args, timeout=120): runtime.run(*args, log=log, timeout=timeout)
            if group == 'unit':
                result['checks'] = runtime.run_unit(root, log)
            elif group in TEST_GROUPS:
                from swift_module_runner import run_swift_group
                result['checks'] = run_swift_group(runtime.PROJECT, group, root, log)
            elif group == 'native-policy':
                binary = root / 'verify-native-policy'
                execute('xcrun', 'swiftc', '-O', '-target', platform.machine() + '-apple-macosx14.0',
                        runtime.PROJECT / 'native/App/RuntimeClock.swift',
                        runtime.PROJECT / 'native/Protocol/BridgeProtocol.swift', runtime.PROJECT / 'native/Calendar/CalendarSession.swift', runtime.PROJECT / 'native/Calendar/CalendarOccurrence.swift',
                        *sorted((runtime.PROJECT / 'native/YouTube').glob('*.swift')),
                        runtime.PROJECT / 'native/Verification/MemoryYouTubePlayer.swift', runtime.PROJECT / 'native/App/tests/native-policy.swift', '-o', binary)
                execute(binary, root / 'native-policy.json')
                report = json.loads((root / 'native-policy.json').read_text())
                assert report['passed'] and all(check['passed'] for check in report['checks']), report
                result['checks'] = len(report['checks'])
            elif group == 'native-audio':
                binary = root / 'verify-native-audio'
                execute('xcrun', 'swiftc', '-O', '-target', platform.machine() + '-apple-macosx14.0',
                        '-framework', 'AVFoundation', runtime.PROJECT / 'native/Protocol/BridgeProtocol.swift',
                        runtime.PROJECT / 'native/Audio/audio.swift', *sorted((runtime.PROJECT / 'native/YouTube').glob('*.swift')),
                        runtime.PROJECT / 'native/Playback/PlaybackCoordinator.swift', runtime.PROJECT / 'native/Verification/MemoryYouTubePlayer.swift',
                        runtime.PROJECT / 'native/Playback/tests/native-audio.swift', '-o', binary)
                execute(binary, root / 'native-audio')
                result['checks'] = runtime.validate_report(root / 'native-audio/native-audio-report.json', group)
            else:
                binary = runtime.isolated_bundle(root, group, source)
                if group == 'notch-snapshots':
                    execute(binary, '--notch-snapshots', root)
                    report = json.loads((root / 'notch-snapshots.json').read_text())
                    assert report['passed'] and report['verification']['becameActive'] is False, report
                    assert all((root / name).is_file() for name in report['files']), report
                    result['checks'] = len(report['checks'])
                    execute(sys.executable, runtime.PROJECT / 'native/Notch/tests/notch-updates.py',
                            '--output', root / 'updates', '--runner-snapshot')
                    updates = json.loads((root / 'updates/result.json').read_text())
                    assert updates['checks'] and all(updates['checks'].values()), updates
                    result['checks'] += len(updates['checks'])
                else:
                    if group == 'music': runtime.music_fixture(root / 'music')
                    for name, directory, theme in GROUPS[group]:
                        if name == 'music-restore': (root / 'music/personal.wav').unlink()
                        command = [binary, '--verify', runtime.PROJECT / scenario_path(name), root / directory]
                        if theme: command += ['--verify-theme', theme]
                        execute(*command, timeout=300 if name == 'youtube-shuffle' else 120)
                        result['checks'] += runtime.validate_report(root / directory / (name + '.json'), group, theme)
            result['passed'] = True
    except Exception as error:
        result['error'] = str(error)
    finally:
        # The group's test bundles are not evidence: unregister and remove them (bundles.py), pass or fail.
        bundles.discard(bundles.APPS / group)
        if group not in TEST_GROUPS and group not in ('unit', 'native-policy', 'native-audio'):
            bundles.forget_preferences(runtime.verification_bundle_id(group))
        result['elapsedSeconds'] = time.perf_counter() - started
        (root / 'result.json').write_text(json.dumps(result, indent=2) + '\n')
    print(f"{group}: {'OK' if result['passed'] else 'FALLO'} ({result['checks']} checks, {result['elapsedSeconds']:.2f} s); {root}", flush=True)
    return result
