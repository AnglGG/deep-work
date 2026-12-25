"""Install a verified candidate as ~/Applications/Deep Work.app — the only way Deep Work should be installed.

Usage: python3 scripts/install.py [candidate.app] [--dry-run]
       python3 scripts/install.py [candidate.app] --when-closed  # waits for Ángel to quit Deep Work, then installs
       python3 scripts/install.py --check candidate.app     # CI: icon + bundle id + signature, ignores a running app
       python3 scripts/install.py --latest [--feed URL] [--dry-run]
                                                             # first install: newest release from the signed feed

Refuses while Deep Work runs, when the candidate's signature fails or when its icon is not the approved
one (`app_icon.APPROVED_ICON_SOURCE`). Swaps atomically (renamex_np RENAME_SWAP), keeps one backup as a
zip (a zip is never registered by LaunchServices, so an old copy can't lend the Dock its icon), checks
the installed tree equals the candidate and that state.json did not change, then leaves the installed
app as the only `local.angel.deepwork` registered with LaunchServices.
"""
import argparse
import base64
import ctypes
import hashlib
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.request
import xml.etree.ElementTree as ET

sys.path.insert(0, str(Path(__file__).resolve().parent))
from app_icon import APPROVED_ICON_SOURCE, ICON_SOURCE_KEY
import ed25519
import release_info

BUNDLE_ID = 'local.angel.deepwork'
HOME = Path.home()
INSTALLED = HOME / 'Applications/Deep Work.app'
BACKUPS = HOME / 'Applications/Deep Work Backups'
STATE = HOME / 'Library/Application Support/Deep Work/state.json'
LSREGISTER = ('/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework'
              '/Support/lsregister')
RENAME_SWAP = 0x2
TEAM_ID = 'P8S62G64UF'  # Apple Development: Ángel Gallego (FYT3CY62ZP)
SPARKLE = '{http://www.andymatuschak.org/xml-namespaces/sparkle}'


class InstallError(RuntimeError):
    pass


class AppOpen(InstallError):
    pass


def candidate_problems(app):
    """Everything that makes `app` unfit to install; empty when it can go in."""
    problems = []
    plist = app / 'Contents/Info.plist'
    if not plist.exists(): return [f'{app} is not a Deep Work bundle']
    info = plistlib.loads(plist.read_bytes())
    if info.get('CFBundleIdentifier') != BUNDLE_ID: problems.append(f'bundle id {info.get("CFBundleIdentifier")}')
    source = info.get(ICON_SOURCE_KEY)
    if source != APPROVED_ICON_SOURCE:
        problems.append(f'icon source {str(source)[:12]} is not the approved {APPROVED_ICON_SOURCE[:12]} '
                        '(built from an old branch?)')
    if not (app / 'Contents/Resources/AppIcon.icns').exists(): problems.append('AppIcon.icns missing')
    return problems


def check(candidate):
    """What CI runs on a build: the install checks that do not depend on this Mac (no running-app check)."""
    candidate = candidate.resolve()
    problems = candidate_problems(candidate)
    if subprocess.run(['codesign', '--verify', '--deep', '--strict', str(candidate)], capture_output=True).returncode:
        problems.append('signature does not verify (strict/deep)')
    if problems: raise InstallError('; '.join(problems))
    return f'{candidate}: installable (icon {APPROVED_ICON_SOURCE[:12]}, signature strict/deep)'


def team(app):
    details = subprocess.run(['codesign', '-dv', str(app)], capture_output=True, text=True).stderr
    match = re.search(r'^TeamIdentifier=(\S+)$', details, re.M)
    return match.group(1) if match else None


def newest(feed_xml):
    """Newest appcast item."""
    found = [(int(item.find(SPARKLE + 'version').text), item) for item in ET.fromstring(feed_xml).iter('item')]
    if not found: raise InstallError('no release in the feed')
    return max(found, key=lambda pair: pair[0])[1]


def download_latest(feed, public_key, work):
    """Downloads the newest release and checks its EdDSA signature against the pinned key before unpacking."""
    with urllib.request.urlopen(feed, timeout=60) as response: item = newest(response.read())
    enclosure = item.find('enclosure')
    archive = work / 'release.zip'
    with urllib.request.urlopen(enclosure.get('url'), timeout=600) as response, archive.open('wb') as output:
        shutil.copyfileobj(response, output)
    data = archive.read_bytes()
    if str(len(data)) != enclosure.get('length'): raise InstallError('download length differs from the feed')
    signature = base64.b64decode(enclosure.get(SPARKLE + 'edSignature') or '')
    if not ed25519.verify(base64.b64decode(public_key), data, signature):
        raise InstallError('EdDSA signature of the download does not match the pinned public key')
    subprocess.run(['ditto', '-x', '-k', str(archive), str(work / 'app')], check=True, capture_output=True)
    candidate = next((work / 'app').glob('*.app'))
    if team(candidate) != TEAM_ID: raise InstallError(f'code signature team {team(candidate)} is not {TEAM_ID}')
    return candidate


def running():
    return subprocess.run(['pgrep', '-x', 'DeepWork'], capture_output=True).returncode == 0


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest() if path.exists() else None


def registered_copies():
    """Paths LaunchServices holds for Deep Work's bundle id (any build, worktree or backup)."""
    dump = subprocess.run([LSREGISTER, '-dump'], capture_output=True, text=True).stdout
    paths = set()
    for block in dump.split('-' * 80):
        if re.search(r'^identifier:\s+' + re.escape(BUNDLE_ID) + r'\s*$', block, re.M):
            match = re.search(r'^path:\s+(.+?)(?: \(0x[0-9a-f]+\))?\s*$', block, re.M)
            if match: paths.add(match.group(1))
    return sorted(paths)


def swap(a, b):
    libc = ctypes.CDLL(None, use_errno=True)
    if libc.renamex_np(os.fsencode(a), os.fsencode(b), RENAME_SWAP) != 0:
        raise InstallError(f'renamex_np failed: {os.strerror(ctypes.get_errno())}')


def run(*command):
    subprocess.run(command, check=True, capture_output=True)


def install(candidate, dry_run=False):
    candidate = candidate.resolve()
    problems = candidate_problems(candidate)
    if subprocess.run(['codesign', '--verify', '--deep', '--strict', str(candidate)], capture_output=True).returncode:
        problems.append('signature does not verify (strict/deep)')
    if problems: raise InstallError('; '.join(problems))
    if running(): raise AppOpen('Deep Work is open: close it first')
    if dry_run: return 'dry run: candidate is installable'
    tag = time.strftime('%Y%m%dT%H%M%SZ', time.gmtime())
    state_before = digest(STATE)
    staged = INSTALLED.with_name('.Deep Work.app.new')
    if staged.exists(): shutil.rmtree(staged)
    run('ditto', str(candidate), str(staged))
    os.utime(staged)  # ditto keeps the build folder's old date, and the Dock keeps the old icon of an app whose date is the same.
    if running():  # opened again while the copy was being made
        shutil.rmtree(staged)
        raise AppOpen('Deep Work is open: close it first')
    backup = None
    if INSTALLED.exists():
        swap(staged, INSTALLED)  # staged now holds the previous install
        BACKUPS.mkdir(parents=True, exist_ok=True)
        backup = BACKUPS / f'{tag}.zip'
        run('ditto', '-c', '-k', '--keepParent', str(staged), str(backup))
        shutil.rmtree(staged)
        for old in BACKUPS.iterdir():
            if old != backup: shutil.rmtree(old) if old.is_dir() else old.unlink()
    else:
        staged.rename(INSTALLED)
    if subprocess.run(['diff', '-rq', str(candidate), str(INSTALLED)], capture_output=True).returncode:
        raise InstallError('installed tree differs from the candidate')
    run('codesign', '--verify', '--deep', '--strict', str(INSTALLED))
    if digest(STATE) != state_before: raise InstallError('state.json changed during the install')
    run(LSREGISTER, '-f', str(INSTALLED))
    stray = [path for path in registered_copies() if Path(path) != INSTALLED]
    for path in stray: subprocess.run([LSREGISTER, '-u', path], capture_output=True)
    left = [path for path in registered_copies() if Path(path) != INSTALLED]
    lines = [f'installed {INSTALLED} ({tag})', f'backup {backup}' if backup else 'no previous install',
             f'state.json unchanged ({(state_before or "absent")[:12]})',
             f'LaunchServices: unregistered {len(stray)} other copies, {len(left)} left']
    return '\n'.join(lines + left)


def install_when_closed(candidate, sleep=time.sleep):
    """Install the first time Deep Work is closed. It never closes or opens the app: that is Ángel's."""
    before = digest(INSTALLED / 'Contents/MacOS/DeepWork')
    with tempfile.TemporaryDirectory() as work:
        kept = Path(work) / 'Deep Work.app'  # the build folder may be rebuilt while this waits
        run('ditto', str(candidate.resolve()), str(kept))
        while True:
            if digest(INSTALLED / 'Contents/MacOS/DeepWork') != before:
                raise InstallError('another version was installed while waiting')
            try: return install(kept)
            except AppOpen: sleep(2)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('candidate', type=Path, nargs='?',
                        default=Path(__file__).resolve().parents[1] / 'build/Deep Work.app')
    parser.add_argument('--dry-run', action='store_true')
    parser.add_argument('--when-closed', action='store_true', help='wait until Deep Work is closed, then install')
    parser.add_argument('--check', action='store_true', help='only the checks CI can run on a build')
    parser.add_argument('--latest', action='store_true', help='download and install the newest release')
    parser.add_argument('--feed', default=release_info.FEED_URL)
    args = parser.parse_args()
    if args.when_closed and (args.dry_run or args.check): parser.error('--when-closed installs: no --dry-run or --check')
    put = install_when_closed if args.when_closed else lambda candidate: install(candidate, args.dry_run)
    try:
        if args.check: print(check(args.candidate)); sys.exit(0)
        if not args.latest: print(put(args.candidate)); sys.exit(0)
        key = release_info.public_key(Path(__file__).resolve().parents[1])
        if not key: raise InstallError('no public EdDSA key (scripts/sparkle-public-key.txt)')
        with tempfile.TemporaryDirectory() as work:
            candidate = download_latest(args.feed, key, Path(work))
            print(put(candidate))
    except InstallError as error:
        sys.exit(f'install refused: {error}')
