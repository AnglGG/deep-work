"""Stable check/verify entry and runtime shared by isolated group workers."""
import hashlib
import json
import plistlib
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import wave
from groups import GROUPS, SERIAL_GROUPS, VISUAL_GROUPS
import bundles

PROJECT = Path(__file__).resolve().parents[1]
WORKTREE = PROJECT
sys.path.insert(0, str(PROJECT / 'scripts'))
# Imported workers resolve this same runtime even through the CLI entry point.
sys.modules['runner'] = sys.modules[__name__]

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


def verification_bundle_id(group):
    # Stable per checkout and group (one preferences domain, emptied around each use), distinct across worktrees.
    return 'local.angel.deepwork.verify.' + hashlib.sha256(str(WORKTREE.resolve()).encode()).hexdigest()[:12] + '.' + group


def isolated_bundle(root, group, source):
    # One fixed bundle per group (bundles.py): replaced on each use, unregistered and removed when the group ends.
    app = bundles.bundle_path(group, 'Deep Work.app')
    shutil.copytree(source, app)
    info_path = app / 'Contents/Info.plist'
    info = plistlib.loads(info_path.read_bytes())
    info['CFBundleIdentifier'] = verification_bundle_id(group)
    bundles.forget_preferences(info['CFBundleIdentifier'])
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

from runner_unit import run_unit
from runner_group import run_group, verify_group
from runner_schedule import execute_groups
from runner_execution import main, verify

if __name__ == '__main__':
    try:
        sys.exit(main(sys.argv[1:]))
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)
