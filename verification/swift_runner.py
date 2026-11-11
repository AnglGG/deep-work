"""Native vertical slice: module build, local AppKit events, snapshots, process restore."""
import json
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys


def run_swift_session(project, root, log):
    sys.path.insert(0, str(project / 'scripts'))
    from swift_targets import build
    sys.path.insert(0, str(project / 'scripts/tests'))
    from bundles import bundle_path
    app = bundle_path('swift-session', 'NativeSession.app')
    contents = app / 'Contents'
    built = build(project, root / 'modules', log)
    (contents / 'MacOS').mkdir(parents=True)
    (contents / 'Frameworks').mkdir()
    binary = contents / 'MacOS' / built.name
    shutil.copy2(built, binary)
    for library in built.parent.glob('*.dylib'):
        target = contents / 'Frameworks' / library.name
        shutil.copy2(library, target)
        subprocess.run(['codesign', '--force', '--sign', '-', str(target)], check=True, stdout=log, stderr=log)
    (contents / 'Info.plist').write_bytes(plistlib.dumps({
        'CFBundleExecutable': binary.name, 'CFBundleIdentifier': 'local.deepwork.swift.fixture',
        'CFBundlePackageType': 'APPL', 'LSBackgroundOnly': True, 'LSMinimumSystemVersion': '14.0'}))
    subprocess.run(['codesign', '--force', '--sign', '-', str(app)], check=True, stdout=log, stderr=log)
    subprocess.run(['codesign', '--verify', '--deep', '--strict', str(app)], check=True, stdout=log, stderr=log)
    for arguments in [[], ['--restore']]:
        subprocess.run([str(binary), str(root), str(project / 'native-swift/Session/UI/tests/reference'), *arguments], check=True, stdout=log, stderr=log, timeout=120)
    count = 0
    for name in ['native-session', 'native-restore']:
        data = json.loads((root / (name + '.json')).read_text())
        assert data['passed'] and data['checks'] and all(check['passed'] for check in data['checks']), data
        assert data['verification']['becameActive'] is False and data['windowCountVisible'] == 0, data
        count += len(data['checks'])
    assert not list(root.glob('*.png'))  # Visual coverage belongs to SessionUI/tests.
    subprocess.run(['node', str(project / 'native-swift/Composition/Session/tests/compatibility.mjs'),
                    str(root / 'lifecycle/state.json')], check=True, stdout=log, stderr=log)
    count += 1
    from swift_boundaries import validate_compiler_boundary
    validate_compiler_boundary(project, root / 'modules', root, log)
    from swift_registry_smoke import validate_registry_extensions
    return count + 1 + validate_registry_extensions(project, root, log)
