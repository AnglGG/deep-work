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
RELEASE_ENVIRONMENT = ('DEEPWORK_BUILD_NUMBER', 'DEEPWORK_SHORT_VERSION', 'DEEPWORK_CHANNEL', 'DEEPWORK_FEED_URL',
                       'DEEPWORK_SPARKLE_PUBLIC_KEY', 'DEEPWORK_SIGN_IDENTITY')


def digest(paths, base=PROJECT):
    value = hashlib.sha256()
    for path in sorted(paths):
        if path.is_file():
            value.update(str(path.relative_to(base)).encode() + b'\0')
            value.update(path.read_bytes())
    return value.hexdigest()


def fingerprints(project=PROJECT):
    return {
        'native': digest([p for name in ('native', 'native-swift', 'native-entry') for p in (project / name).rglob('*') if p.name != '.DS_Store' and 'tests' not in p.relative_to(project).parts], project),
        'resources': digest([p for name in ('web', 'music', 'vendor') for p in (project / name).rglob('*') if p.name != '.DS_Store' and 'tests' not in p.relative_to(project).parts], project),
        'recipe': digest([project / 'scripts/build.sh', project / 'scripts/build_state.py', project / 'scripts/icon.swift', project / 'scripts/native_app_build.py', project / 'scripts/app_icon.py', project / 'scripts/swift_targets.py', project / 'scripts/swift_registry.py', project / 'scripts/swift_sources.py', project / 'scripts/swift_test_contracts.py', project / 'scripts/build_legacy_reference.sh', project / 'scripts/sparkle.py', project / 'scripts/release_info.py', project / 'scripts/sparkle-public-key.txt'], project),
        # Release identity given by the environment (CI, rehearsals); the local commit count alone does not force a build.
        'release': hashlib.sha256(json.dumps({key: os.environ.get(key, '') for key in RELEASE_ENVIRONMENT}, sort_keys=True).encode()).hexdigest(),
    }


def build_action(current, previous, binary_exists):
    if not binary_exists or any(current[key] != previous.get(key) for key in ('native', 'recipe', 'release')):
        return 'compile'
    return 'resources' if current['resources'] != previous.get('resources') else 'reuse'


def ensure_build(force=False, snapshot=None, legacy_reference=False):
    app = PROJECT / "build/legacy-reference/Deep Work.app" if legacy_reference else APP
    manifest = PROJECT / "build/legacy-reference-manifest.json" if legacy_reference else MANIFEST
    (PROJECT / 'build').mkdir(exist_ok=True)
    with (PROJECT / 'build/.build.lock').open('w') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        current = fingerprints()
        try:
            previous = json.loads(manifest.read_text())
        except (OSError, ValueError):
            previous = {}
        binary = app / 'Contents/MacOS/DeepWork'
        action = 'compile' if force else build_action(current, previous, binary.is_file())
        artifacts = [binary] + list((app / 'Contents/Frameworks').glob('*.dylib'))
        if action != 'compile' and previous.get('binary') != digest(artifacts):
            action = 'compile'
        print('Build: ' + {'compile': 'compilar Swift + recursos + firma', 'resources': 'actualizar recursos + firma (sin Swift)', 'reuse': 'reutilizar; fuentes idénticas'}[action], flush=True)
        if action != 'reuse':
            command = ['zsh', str(PROJECT / 'scripts/build.sh')]
            if action == 'resources': command.append('--resources-only')
            subprocess.run(command, env={**os.environ, 'DEEPWORK_BUILD_LOCKED': '1', 'DEEPWORK_LEGACY_REFERENCE': '1' if legacy_reference else '0'}, check=True)
            current['binary'] = digest([binary] + list((app / 'Contents/Frameworks').glob('*.dylib')))
            # Record the inputs from before compilation: an edit during build remains stale.
            with tempfile.NamedTemporaryFile(mode='w', dir=manifest.parent, delete=False) as output:
                json.dump(current, output, indent=2)
                temporary = output.name
            os.replace(temporary, manifest)
        if fingerprints() != {key: current[key] for key in ('native', 'resources', 'recipe', 'release')}:
            raise RuntimeError('Las fuentes cambiaron durante la build; ejecuta de nuevo.')
        if snapshot is not None:
            shutil.copytree(app, snapshot)
        return action


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--force', action='store_true')
    args = parser.parse_args()
    ensure_build(args.force)
