"""Native desktop harness launches from an isolated bundle with the actual module graph."""
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys


def desktop_bundle(project, root, binary, log, *, slot='swift-desktop'):
    # Build/validate the real product recipe with ad-hoc identity; never run its personal factories.
    sys.path.insert(0, str(Path(project) / 'scripts'))
    from native_app_build import package
    # Fixed path (bundles.py): replaced on each use, unregistered and removed when the group ends.
    from bundles import bundle_path
    app = package(project, bundle_path(slot, 'NativeProduct.app'), '-', log, modules=binary.parent)
    contents = app / 'Contents'
    resources = contents / 'Resources'
    assert not (resources / 'web').exists()
    forbidden = {'tests', 'fixtures', 'research', 'native', 'native-swift', 'verification'}
    assert not any(path.name in forbidden for path in contents.rglob('*'))
    assert not list(resources.rglob('*.html')) and not list(resources.rglob('*.js'))
    info_path = contents / 'Info.plist'
    info = plistlib.loads(info_path.read_bytes())
    info.update(CFBundleIdentifier='local.deepwork.native.desktop.fixture', LSBackgroundOnly=True)
    info_path.write_bytes(plistlib.dumps(info))
    # Replace only the entry with the injected harness. All real product modules remain.
    target = contents / 'MacOS/DeepWork'
    shutil.copy2(binary, target)
    for library in binary.parent.glob('*.dylib'):
        shutil.copy2(library, contents / 'Frameworks' / library.name)
    for library in (contents / 'Frameworks').glob('*.dylib'):
        subprocess.run(['codesign', '--force', '--sign', '-', str(library)], check=True, stdout=log, stderr=log)
    subprocess.run(['codesign', '--force', '--sign', '-', str(app)], check=True, stdout=log, stderr=log)
    subprocess.run(['codesign', '--verify', '--deep', '--strict', str(app)], check=True, stdout=log, stderr=log)
    return target
