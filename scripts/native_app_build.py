"""Package only the real Swift composition; legacy UI is never shipped in this bundle."""
import argparse
import os
from pathlib import Path
import platform
import plistlib
import re
import shutil
import subprocess
from swift_targets import build
from swift_registry import load, ordered
from app_icon import ensure_icon


def package(project, app, identity, log=None, modules=None):
    project, app = Path(project), Path(app)
    output = Path(modules) if modules else app.parent / (app.stem.replace(' ', '-') + '-modules')
    if modules is None: build(project, output, log, module='DesktopComposition')
    contents = app / 'Contents'
    for name in ('MacOS', 'Frameworks', 'Resources'):
        (contents / name).mkdir(parents=True, exist_ok=True)
    registry = load(project)
    names = ordered(registry, ['DesktopComposition'])
    command = ['xcrun', 'swiftc', '-O', '-target', platform.machine() + '-apple-macosx14.0',
               '-I', str(output), '-L', str(output)] + ['-l' + name for name in names]
    command += ['-Xlinker', '-rpath', '-Xlinker', '@executable_path/../Frameworks',
                str(project / 'native-entry/main.swift'), '-o', str(contents / 'MacOS/DeepWork')]
    subprocess.run(command, check=True, stdout=log, stderr=log)
    for name in names:
        target = contents / 'Frameworks' / ('lib' + name + '.dylib')
        shutil.copy2(output / target.name, target)
        subprocess.run(['codesign', '--force', '--sign', identity, str(target)], check=True, stdout=log, stderr=log)
    resources = contents / 'Resources'
    if (resources / 'web').exists(): shutil.rmtree(resources / 'web')
    shutil.copytree(project / 'music', resources / 'music', dirs_exist_ok=True)
    icon = ensure_icon(project, log)
    shutil.copy2(icon, resources / icon.name)
    (contents / 'Info.plist').write_bytes(plistlib.dumps({
        'CFBundleExecutable': 'DeepWork', 'CFBundleIdentifier': 'local.angel.deepwork',
        'CFBundleName': 'Deep Work', 'CFBundleDisplayName': 'Deep Work', 'CFBundleIconFile': 'AppIcon',
        'CFBundlePackageType': 'APPL', 'CFBundleVersion': '1', 'CFBundleShortVersionString': '0.1.0',
        'LSMinimumSystemVersion': '14.0', 'NSHighResolutionCapable': True,
        'NSSupportsAutomaticTermination': False,
        'NSCalendarsFullAccessUsageDescription': 'Deep Work guarda las sesiones en el calendario que elijas y elimina su evento cuando borras una sesión.'}))
    subprocess.run(['codesign', '--force', '--sign', identity, str(app)], check=True, stdout=log, stderr=log)
    subprocess.run(['codesign', '--verify', '--deep', '--strict', str(app)], check=True, stdout=log, stderr=log)
    return app


def development_identity():
    # Resolve the required certificate by SHA-1: codesign can misdecode accented names.
    output = subprocess.check_output(['security', 'find-identity', '-v', '-p', 'codesigning'], text=True)
    for line in output.splitlines():
        if 'Apple Development:' in line and '(FYT3CY62ZP)' in line:
            match = re.search(r'\b[0-9A-F]{40}\b', line)
            if match: return match.group()
    raise RuntimeError('Required Apple Development identity FYT3CY62ZP is unavailable')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('app', type=Path)
    args = parser.parse_args()
    package(Path(__file__).resolve().parents[1], args.app,
            os.environ.get('DEEPWORK_SIGN_IDENTITY') or development_identity())
