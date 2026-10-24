"""Content fingerprints and a lock shared by build/check/verify (stdlib only)."""
import argparse
import fcntl
import hashlib
import json
import os
from pathlib import Path
import subprocess
import shutil
import tempfile

PROJECT = Path(__file__).resolve().parents[1]
APP = PROJECT / 'build/Deep Work.app'
MANIFEST = PROJECT / 'build/source-manifest.json'


def digest(paths, base=PROJECT):
    value = hashlib.sha256()
    for path in sorted(paths):
        if path.is_file():
            value.update(str(path.relative_to(base)).encode() + b'\0')
            value.update(path.read_bytes())
    return value.hexdigest()


def fingerprints(project=PROJECT):
    return {
        'native': digest([p for name in ('native', 'native-swift') for p in (project / name).rglob('*') if p.name != '.DS_Store'], project),
        'resources': digest([p for name in ('web', 'music') for p in (project / name).rglob('*') if p.name != '.DS_Store'], project),
        'recipe': digest([project / 'scripts/build.sh', project / 'scripts/build_state.py', project / 'scripts/icon.swift'], project),
    }


def build_action(current, previous, binary_exists):
    if not binary_exists or any(current[key] != previous.get(key) for key in ('native', 'recipe')):
        return 'compile'
    return 'resources' if current['resources'] != previous.get('resources') else 'reuse'


def ensure_build(force=False, snapshot=None):
    (PROJECT / 'build').mkdir(exist_ok=True)
    with (PROJECT / 'build/.build.lock').open('w') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        current = fingerprints()
        try:
            previous = json.loads(MANIFEST.read_text())
        except (OSError, ValueError):
            previous = {}
        binary = APP / 'Contents/MacOS/DeepWork'
        action = 'compile' if force else build_action(current, previous, binary.is_file())
        if action != 'compile' and previous.get('binary') != digest([binary]):
            action = 'compile'
        print('Build: ' + {'compile': 'compilar Swift + recursos + firma', 'resources': 'actualizar recursos + firma (sin Swift)', 'reuse': 'reutilizar; fuentes idénticas'}[action], flush=True)
        if action != 'reuse':
            command = ['zsh', str(PROJECT / 'scripts/build.sh')]
            if action == 'resources': command.append('--resources-only')
            subprocess.run(command, env={**os.environ, 'DEEPWORK_BUILD_LOCKED': '1'}, check=True)
            current['binary'] = digest([binary])
            # Record the inputs from before compilation: an edit during build remains stale.
            with tempfile.NamedTemporaryFile(mode='w', dir=MANIFEST.parent, delete=False) as output:
                json.dump(current, output, indent=2)
                temporary = output.name
            os.replace(temporary, MANIFEST)
        if fingerprints() != {key: current[key] for key in ('native', 'resources', 'recipe')}:
            raise RuntimeError('Las fuentes cambiaron durante la build; ejecuta de nuevo.')
        if snapshot is not None:
            shutil.copytree(APP, snapshot)
        return action


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--force', action='store_true')
    args = parser.parse_args()
    ensure_build(args.force)
