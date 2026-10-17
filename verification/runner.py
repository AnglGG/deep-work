"""Offline verification groups. No installed app, real user state or live tests."""
import json
import platform
import plistlib
import re
import time
import struct
import subprocess
import sys
import wave
from datetime import datetime
from pathlib import Path

PROJECT = Path(__file__).resolve().parents[1]
APP = PROJECT / 'build/Deep Work.app'
BINARY = APP / 'Contents/MacOS/DeepWork'
# (script, output relative directory, optional appearance). Restore dependencies
# deliberately share a directory; selecting a group always runs the whole chain.
GROUPS = {
    'unit': [],
    'core': [(name, '.', None) for name in ('smoke', 'restore', 'controls', 'restore-controls', 'background', 'progress', 'review', 'legacy-review-restore')],
    'appearance': [(name, theme if name == 'appearance' else theme + '/paused', theme) for theme in ('light', 'dark')
                   for name in ('appearance', 'paused-appearance')] +
                  [('simplify-appearance', f'matrix/{theme}-{size}-{surface}', theme)
                   for theme in ('light', 'dark') for size in ('compact', 'normal')
                   for surface in ('ready', 'session', 'close', 'history')] +
                  [('youtube-appearance', f'youtube-matrix/{theme}-{size}-{surface}', theme)
                   for theme in ('light', 'dark') for size in ('compact', 'normal')
                   for surface in ('playing', 'editing', 'error', 'ordered')],
    'premium-dial': [('premium-dial', 'premium-dial', None), ('premium-dial-restore', 'premium-dial', None)] +
                    [('premium-dial-appearance', f'dial-matrix/{theme}-{size}-{surface}', theme)
                     for theme in ('light', 'dark') for size in ('compact', 'normal')
                     for surface in ('ready', 'dragging', 'focus')],
    'audio': [('audio', 'audio', None)],
    'motion': [('motion', 'motion', None)],
    'music': [('music', 'music', None), ('music-restore', 'music', None)],
    'custom': [('custom-session', 'custom', None), ('custom-restore', 'custom', None)],
    'custom-ready': [('custom-ready', 'custom-ready', None)],
    'youtube': [('youtube', 'youtube', None), ('youtube-restore', 'youtube', None),
                ('youtube-controls', 'youtube-controls', None), ('youtube-controls-restore', 'youtube-controls', None)],
    'youtube-shuffle': [('youtube-shuffle', 'youtube-shuffle', None), ('youtube-shuffle-restore', 'youtube-shuffle', None)],
    'calendar': [('calendar', 'calendar', None), ('calendar-restore', 'calendar', None),
                 ('calendar-live', 'calendar-live-fake', None)] +
                [('calendar-appearance', f'calendar-{theme}-{size}', theme)
                 for theme in ('light', 'dark') for size in ('normal', 'compact')],
    'native-audio': [],
    'native-policy': [],
    'notch-snapshots': [],
}


def run(*args):
    subprocess.run([str(arg) for arg in args], cwd=PROJECT, check=True)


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
    if group == 'appearance':
        assert data['theme'] == theme, (path, data)
    if group == 'calendar':
        assert data['calendarBackend'] == 'fake', (path, data)
    if group == 'music' and path.stem == 'music':
        probe = data['silenceAtSeven']
        assert probe['outputMuted'] is True and probe['outputGain'] == 0 and abs(probe['volume'] - .07) < .001, (path, probe)
    return len(data['checks'])


def main(args):
    if args == ['--list']:
        for group, scripts in GROUPS.items():
            print(group + ': ' + ('node --test tests/unit' if group == 'unit' else ', '.join(name for name, _, _ in scripts) or {'native-policy': 'native-policy.swift (Foundation, no UI)',
                 'notch-snapshots': 'offscreen snapshots'}.get(group, 'native-audio.swift')))
        return
    unknown = [arg for arg in args if arg not in GROUPS]
    if unknown:
        raise SystemExit('Grupos desconocidos: ' + ', '.join(unknown) + '. Usa --list.')
    selected = list(dict.fromkeys(args)) if args else list(GROUPS)
    root = PROJECT / 'verification/runtime' / datetime.now().strftime('%Y%m%d-%H%M%S-%f')
    root.mkdir(parents=True)
    print('Evidencias: ' + str(root), flush=True)
    counts = {}
    if 'unit' in selected:
        started = time.perf_counter()
        result = subprocess.run(['node', '--test', '--test-reporter=tap', 'tests/unit'], cwd=PROJECT,
                                text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        elapsed = time.perf_counter() - started
        (root / 'unit.tap').write_text(result.stdout)
        print(result.stdout, end='', flush=True)
        if result.returncode:
            raise subprocess.CalledProcessError(result.returncode, result.args)
        tests = re.search(r'^# tests (\d+)$', result.stdout, re.MULTILINE)
        assert tests and elapsed < 1, ('Unit suite must finish under one second', elapsed)
        counts['unit'] = int(tests.group(1))
        (root / 'unit.json').write_text(json.dumps({'passed': True, 'checks': counts['unit'],
                                                   'elapsedSeconds': elapsed}, indent=2) + '\n')
        print(f'unit: {counts["unit"]} comprobaciones superadas en {elapsed:.6f} s', flush=True)
    if any(group != 'unit' for group in selected):
        for script in (PROJECT / 'web').rglob('*.js'):
            run('node', '--check', script)
        run('plutil', '-lint', APP / 'Contents/Info.plist')
        run('codesign', '--verify', '--deep', '--strict', APP)
        info = plistlib.loads((APP / 'Contents/Info.plist').read_bytes())
        assert 'NSAppleEventsUsageDescription' not in info
    for group in selected:
        if group == 'unit':
            continue
        if group == 'notch-snapshots':
            continue
        if group == 'native-policy':
            binary = PROJECT / 'build/verify-native-policy'
            run('xcrun', 'swiftc', '-O', '-target', platform.machine() + '-apple-macosx14.0',
                PROJECT / 'native/Protocol/BridgeProtocol.swift',
                PROJECT / 'native/Calendar/CalendarSession.swift',
                *sorted((PROJECT / 'native/YouTube').glob('*.swift')),
                PROJECT / 'native/Verification/MemoryYouTubePlayer.swift',
                PROJECT / 'verification/native-policy.swift', '-o', binary)
            run(binary, root / 'native-policy.json')
            report = json.loads((root / 'native-policy.json').read_text())
            assert report['passed'] and all(check['passed'] for check in report['checks']), report
            counts[group] = len(report['checks'])
            print(f'{group}: {counts[group]} comprobaciones superadas', flush=True)
            continue
        reports = []
        if group == 'music':
            music_fixture(root / 'music')
        for name, directory, theme in GROUPS[group]:
            if name == 'music-restore':
                (root / 'music/personal.wav').unlink()
            command = [BINARY, '--verify', PROJECT / 'verification' / (name + '.js'), root / directory]
            if theme:
                command += ['--verify-theme', theme]
            run(*command)
            reports.append((root / directory / (name + '.json'), theme))
        if group == 'native-audio':
            native_binary = PROJECT / 'build/verify-native-audio'
            run('xcrun', 'swiftc', '-O', '-target', platform.machine() + '-apple-macosx14.0',
                '-framework', 'AVFoundation', PROJECT / 'native/Protocol/BridgeProtocol.swift', PROJECT / 'native/Audio/audio.swift',
                PROJECT / 'verification/native-audio.swift', '-o', native_binary)
            run(native_binary, root / 'native-audio')
            reports.append((root / 'native-audio/native-audio-report.json', None))
        counts[group] = sum(validate_report(path, group, theme) for path, theme in reports)
        print(f'{group}: {counts[group]} comprobaciones superadas', flush=True)
    # Explicit selection and the full suite render offscreen; no panel is shown.
    if 'notch-snapshots' in selected:
        run(BINARY, '--notch-snapshots', root)
        snapshots = json.loads((root / 'notch-snapshots.json').read_text())
        assert snapshots['passed'] and snapshots['verification']['becameActive'] is False, snapshots
        assert all((root / name).is_file() for name in snapshots['files']), snapshots
        counts['notch-snapshots'] = len(snapshots['checks'])
    summary = {'passed': True, 'groups': selected, 'checksByGroup': counts, 'totalChecks': sum(counts.values())}
    (root / 'summary.json').write_text(json.dumps(summary, indent=2) + '\n')
    print(f"Comprobaciones funcionales: {summary['totalChecks']}")
    print('Verificación en segundo plano sin activar la app: OK')
    print('Evidencias: ' + str(root))


if __name__ == '__main__':
    try:
        main(sys.argv[1:])
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)
