"""Install a verified candidate as ~/Applications/Deep Work.app — the only way Deep Work should be installed.

Usage: python3 scripts/install.py [candidate.app] [--dry-run]

Refuses while Deep Work runs, when the candidate's signature fails or when its icon is not the approved
one (`app_icon.APPROVED_ICON_SOURCE`). Swaps atomically (renamex_np RENAME_SWAP), keeps one backup as a
zip (a zip is never registered by LaunchServices, so an old copy can't lend the Dock its icon), checks
the installed tree equals the candidate and that state.json did not change, then leaves the installed
app as the only `local.angel.deepwork` registered with LaunchServices.
"""
import argparse
import ctypes
import hashlib
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parent))
from app_icon import APPROVED_ICON_SOURCE, ICON_SOURCE_KEY

BUNDLE_ID = 'local.angel.deepwork'
HOME = Path.home()
INSTALLED = HOME / 'Applications/Deep Work.app'
BACKUPS = HOME / 'Applications/Deep Work Backups'
STATE = HOME / 'Library/Application Support/Deep Work/state.json'
LSREGISTER = ('/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework'
              '/Support/lsregister')
RENAME_SWAP = 0x2


class InstallError(RuntimeError):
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
    if running(): problems.append('Deep Work is open: close it first')
    if subprocess.run(['codesign', '--verify', '--deep', '--strict', str(candidate)], capture_output=True).returncode:
        problems.append('signature does not verify (strict/deep)')
    if problems: raise InstallError('; '.join(problems))
    if dry_run: return 'dry run: candidate is installable'
    tag = time.strftime('%Y%m%dT%H%M%SZ', time.gmtime())
    state_before = digest(STATE)
    staged = INSTALLED.with_name('.Deep Work.app.new')
    if staged.exists(): shutil.rmtree(staged)
    run('ditto', str(candidate), str(staged))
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


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('candidate', type=Path, nargs='?',
                        default=Path(__file__).resolve().parents[1] / 'build/Deep Work.app')
    parser.add_argument('--dry-run', action='store_true')
    args = parser.parse_args()
    try:
        print(install(args.candidate, args.dry_run))
    except InstallError as error:
        sys.exit(f'install refused: {error}')
