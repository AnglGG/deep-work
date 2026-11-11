"""Test app bundles leave no trace (AGENTS.md «Apps de prueba y limpieza», 11/11/2026).

Every bundle a run builds lives at a fixed path under `runtime/apps/`, one per group (and one product copy),
instead of one per run. Before a bundle is replaced or removed it is unregistered from LaunchServices, and the
runner removes them all when a group or run ends: the evidence (reports, logs, summaries) stays in the run folder,
the `.app` copies do not. Spotlight is told not to index the runtime folder, so it does not register them either.
Bundle identifiers are stable per group; their preferences domain is emptied before and after each use.
"""
from pathlib import Path
import shutil
import subprocess

RUNTIME = Path(__file__).resolve().parent / 'runtime'
APPS = RUNTIME / 'apps'
LSREGISTER = '/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister'


def unindexed(directory):
    directory.mkdir(parents=True, exist_ok=True)
    (directory / '.metadata_never_index').touch()
    return directory


def bundle_path(*parts):
    """A fixed bundle path under runtime/apps; any previous bundle there is unregistered and removed first."""
    unindexed(RUNTIME); unindexed(APPS)
    path = APPS.joinpath(*parts)
    discard(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    return path


def unregister(app):
    subprocess.run([LSREGISTER, '-u', str(app)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)


def discard(path):
    """Unregisters every bundle at or under `path`, then deletes them (a folder is removed whole)."""
    path = Path(path)
    if not path.exists() and not path.is_symlink():
        return
    bundles = [path] if path.suffix == '.app' else sorted(path.rglob('*.app'))
    for app in bundles:
        unregister(app)
    if path.is_dir() and not path.is_symlink():
        shutil.rmtree(path, ignore_errors=True)
    else:
        path.unlink(missing_ok=True)


def forget_preferences(bundle_id):
    """Empties the bundle's preferences domain through cfprefsd and removes its plist."""
    subprocess.run(['defaults', 'delete', bundle_id], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
    (Path.home() / 'Library/Preferences' / (bundle_id + '.plist')).unlink(missing_ok=True)
