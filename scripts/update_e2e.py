"""End to end: an installed build N finds N+1 in a signed feed, downloads it, verifies it and installs it on quit.

Runs the product's updater (native-entry/Updates.swift + Sparkle) inside a headless probe bundle
(`local.angel.deepwork.updateprobe`, no window, no Dock, never Deep Work itself or its data), signed with the
same Apple Development identity as Deep Work. Feed and archives are made by scripts/release.py with a
throwaway EdDSA key and served on 127.0.0.1 by a server that lives only inside this process (Sparkle
refuses file:// feeds). Cases:
  1. focus session active → the check is refused, nothing downloaded, N stays;
  2. stable channel → nightly items are invisible, up to date;
  3. nightly → finds N+1, downloads (delta from N), verifies EdDSA, installs on quit; N+1 on disk, signature valid;
  4. a feed whose signature does not verify → refused, N stays.
Usage: python3 scripts/update_e2e.py --work DIR   (cleans up the probe bundles, defaults and LaunchServices entries)
"""
import argparse
import functools
import http.server
import json
import threading
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import time

PROJECT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PROJECT / 'scripts'))
import sparkle
from native_app_build import development_identity

PROBE_ID = 'local.angel.deepwork.updateprobe'
NAME = 'Deep Work Probe.app'
LSREGISTER = ('/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework'
              '/Support/lsregister')


def compile_probe(work):
    binary = work / 'probe-bin/DeepWorkUpdateProbe'
    binary.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(['xcrun', 'swiftc', '-O', '-target', 'arm64-apple-macosx14.0', *sparkle.compile_flags(),
                    '-Xlinker', '-rpath', '-Xlinker', '@executable_path/../Frameworks',
                    str(PROJECT / 'native-entry/Updates.swift'), str(PROJECT / 'scripts/update_probe/main.swift'),
                    '-o', str(binary)], check=True)
    return binary


def bundle(path, binary, version, public_key, feed, identity):
    if path.exists(): shutil.rmtree(path)
    (path / 'Contents/MacOS').mkdir(parents=True)
    shutil.copy2(binary, path / 'Contents/MacOS/DeepWorkUpdateProbe')
    (path / 'Contents/Info.plist').write_bytes(plistlib.dumps({
        'CFBundleExecutable': 'DeepWorkUpdateProbe', 'CFBundleIdentifier': PROBE_ID, 'CFBundleName': 'Deep Work Probe',
        'CFBundlePackageType': 'APPL', 'CFBundleVersion': str(version), 'CFBundleShortVersionString': f'0.2.0-probe.{version}',
        'LSMinimumSystemVersion': '14.0', 'LSUIElement': True, 'LSBackgroundOnly': True,
        'DeepWorkUpdatesBundle': PROBE_ID, 'DeepWorkUpdateChannel': 'nightly', 'SUPublicEDKey': public_key,
        'SUFeedURL': feed, 'SUEnableAutomaticChecks': True, 'SUAutomaticallyUpdate': True, 'SUAllowsAutomaticUpdates': True,
        'SURequireSignedFeed': True, 'SUVerifyUpdateBeforeExtraction': True, 'SUEnableSystemProfiling': False}))
    sparkle.embed(path, identity, subprocess.DEVNULL)
    subprocess.run(['codesign', '--force', '--sign', identity, str(path)], check=True, capture_output=True)
    subprocess.run(['codesign', '--verify', '--deep', '--strict', str(path)], check=True, capture_output=True)
    return path


REQUESTS = []


class Quiet(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *args): pass
    def do_GET(self):
        REQUESTS.append(self.path)
        super().do_GET()


def version_of(app): return plistlib.loads((app / 'Contents/Info.plist').read_bytes())['CFBundleVersion']


def forget():
    subprocess.run(['defaults', 'delete', PROBE_ID], capture_output=True)


def run_probe(app, log, **environment):
    forget()
    log.write_text('')
    started = time.monotonic()
    result = subprocess.run([str(app / 'Contents/MacOS/DeepWorkUpdateProbe')], capture_output=True, text=True, timeout=240,
                            env={'PATH': '/usr/bin:/bin', 'HOME': str(Path.home()), 'PROBE_LOG': str(log), **environment})
    return {'exit': result.returncode, 'seconds': round(time.monotonic() - started, 1),
            'events': log.read_text().splitlines()}


def wait_for_version(app, version, seconds=120):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        try:
            if version_of(app) == str(version): return True
        except (OSError, ValueError, KeyError): pass
        time.sleep(1)
    return False


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--work', type=Path, required=True)
    args = parser.parse_args()
    work = args.work.resolve()
    if work.exists(): shutil.rmtree(work)
    work.mkdir(parents=True)
    identity = development_identity()
    public = subprocess.run([sys.executable, str(PROJECT / 'scripts/release.py'), 'keys', '--out', str(work / 'keys')],
                            capture_output=True, text=True, check=True).stdout.strip()
    key_file = work / 'keys/sparkle-private-key.txt'
    feed_dir = work / 'feed'
    feed_dir.mkdir()
    handler = functools.partial(Quiet, directory=str(feed_dir))
    server = http.server.ThreadingHTTPServer(('127.0.0.1', 0), handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    base_url = f'http://127.0.0.1:{server.server_address[1]}'
    feed_url = base_url + '/appcast.xml'
    binary = compile_probe(work)
    n, n1 = 100, 101
    installed = bundle(work / 'installed' / NAME, binary, n, public, feed_url, identity)
    published_n = bundle(work / 'build-n' / NAME, binary, n, public, feed_url, identity)
    candidate = bundle(work / 'build-n1' / NAME, binary, n1, public, feed_url, identity)
    release = [sys.executable, str(PROJECT / 'scripts/release.py'), 'prepare', '--channel', 'nightly',
               '--download-base', base_url, '--out', str(feed_dir), '--key-file', str(key_file)]
    subprocess.run(release + ['--app', str(published_n)], check=True, capture_output=True)
    subprocess.run(release + ['--app', str(candidate), '--appcast', str(feed_dir / 'appcast.xml'), '--delta'],
                   check=True, capture_output=True)
    log = work / 'probe.log'
    report = {'feed': str(feed_dir / 'appcast.xml'), 'cases': {}}
    cases = report['cases']
    try:
        focus = run_probe(installed, log, PROBE_FOCUS='1')
        focus['passed'] = any('refused' in e for e in focus['events']) and not any('downloaded' in e for e in focus['events']) \
            and version_of(installed) == str(n)
        cases['focus session blocks the update'] = focus

        stable = run_probe(installed, log, PROBE_CHANNEL='stable')
        stable['passed'] = any('up-to-date' in e for e in stable['events']) and version_of(installed) == str(n)
        cases['stable channel ignores nightly'] = stable

        good_feed = (feed_dir / 'appcast.xml').read_bytes()
        (feed_dir / 'appcast.xml').write_bytes(good_feed.replace(b'0.2.0-probe.101', b'0.2.0-probe.999'))
        tampered = run_probe(installed, log, PROBE_CHANNEL='nightly')
        tampered['passed'] = not any(e.split(' ', 1)[1].startswith('found') for e in tampered['events']) \
            and version_of(installed) == str(n)
        cases['tampered feed is refused'] = tampered
        (feed_dir / 'appcast.xml').write_bytes(good_feed)

        REQUESTS.clear()
        update = run_probe(installed, log, PROBE_CHANNEL='nightly')
        update['requests'] = list(REQUESTS)
        update['usedDelta'] = any(path.endswith('.delta') for path in REQUESTS) and not any(path.endswith('.zip') for path in REQUESTS)
        update['installedOnQuit'] = wait_for_version(installed, n1)
        verify = subprocess.run(['codesign', '--verify', '--deep', '--strict', str(installed)], capture_output=True, text=True)
        update['signatureAfterInstall'] = verify.returncode == 0
        update['quarantine'] = subprocess.run(['xattr', '-p', 'com.apple.quarantine', str(installed)], capture_output=True).returncode == 0
        steps = ['found 101 nightly', 'downloaded 101', 'verified 101', 'ready-on-quit 101']
        update['passed'] = all(any(step in e for e in update['events']) for step in steps) and update['installedOnQuit'] \
            and update['signatureAfterInstall'] and not update['quarantine'] and update['usedDelta']
        cases['nightly: N finds N+1, verifies and installs on quit'] = update
        report['delta'] = sorted(p.name + f' ({p.stat().st_size} B)' for p in feed_dir.iterdir() if p.suffix in ('.zip', '.delta'))
    finally:
        server.shutdown()
        server.server_close()
        forget()
        for app in [*work.glob('*/' + NAME), *work.glob('*/' + NAME + '/Contents/Frameworks/Sparkle.framework/Versions/B/Updater.app')]:
            subprocess.run([LSREGISTER, '-u', str(app)], capture_output=True)  # Sparkle registers its Updater.app too
        for folder in ('installed', 'build-n', 'build-n1', 'probe-bin', 'keys'):
            shutil.rmtree(work / folder, ignore_errors=True)
    report['passed'] = bool(cases) and all(case.get('passed') for case in cases.values())
    print(json.dumps(report, ensure_ascii=False, indent=2))
    return 0 if report['passed'] else 1


if __name__ == '__main__':
    sys.exit(main())
