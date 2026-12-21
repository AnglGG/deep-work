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
from app_icon import ICON_SOURCE_KEY, ensure_icon, icon_source_hash
import release_info
import sparkle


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
    command += sparkle.compile_flags() + ['-Xlinker', '-rpath', '-Xlinker', '@executable_path/../Frameworks']
    command += sorted(str(path) for path in (project / 'native-entry').glob('*.swift'))
    command += ['-o', str(contents / 'MacOS/DeepWork')]
    subprocess.run(command, check=True, stdout=log, stderr=log)
    for name in names:
        target = contents / 'Frameworks' / ('lib' + name + '.dylib')
        shutil.copy2(output / target.name, target)
        subprocess.run(['codesign', '--force', '--sign', identity, str(target)], check=True, stdout=log, stderr=log)
    # A module retired from the registry leaves no library behind in an existing bundle.
    shipped = {'lib' + name + '.dylib' for name in names}
    sparkle.embed(app, identity, log)
    for stale in (contents / 'Frameworks').glob('lib*.dylib'):
        if stale.name not in shipped: stale.unlink()
    resources = contents / 'Resources'
    if (resources / 'web').exists(): shutil.rmtree(resources / 'web')
    shutil.copytree(project / 'music', resources / 'music', dirs_exist_ok=True)
    media_remote(project, resources, identity, log)
    power_watcher(project, contents / 'MacOS', identity, log)
    icon = ensure_icon(project, log)
    shutil.copy2(icon, resources / icon.name)
    (contents / 'Info.plist').write_bytes(plistlib.dumps({
        'CFBundleExecutable': 'DeepWork', 'CFBundleIdentifier': 'local.angel.deepwork',
        'CFBundleName': 'Deep Work', 'CFBundleDisplayName': 'Deep Work', 'CFBundleIconFile': 'AppIcon',
        'CFBundlePackageType': 'APPL', **release_info.info(project),
        'LSMinimumSystemVersion': '14.0', 'NSHighResolutionCapable': True,
        'NSSupportsAutomaticTermination': False, ICON_SOURCE_KEY: icon_source_hash(project),
        'NSCalendarsFullAccessUsageDescription': 'Deep Work guarda las sesiones en el calendario que elijas y elimina su evento cuando borras una sesión.',
        'NSRemindersFullAccessUsageDescription': 'Deep Work muestra las tareas de tu lista «Deep Work» de Recordatorios y las marca como hechas cuando las completas.',
        'NSRemindersUsageDescription': 'Deep Work muestra las tareas de tu lista «Deep Work» de Recordatorios y las marca como hechas cuando las completas.'}))
    subprocess.run(['codesign', '--force', '--sign', identity, str(app)], check=True, stdout=log, stderr=log)
    subprocess.run(['codesign', '--verify', '--deep', '--strict', str(app)], check=True, stdout=log, stderr=log)
    return app


def media_remote(project, resources, identity, log=None):
    """Builds the vendored mediaremote-adapter framework (no CMake on this Mac) next to its Perl launcher."""
    source = project / 'vendor/mediaremote-adapter'
    target = resources / 'MediaRemoteAdapter'
    framework = target / 'MediaRemoteAdapter.framework'
    version = framework / 'Versions/A'
    inputs = [p for p in source.rglob('*') if p.is_file()]
    binary = version / 'MediaRemoteAdapter'
    if binary.exists() and all(p.stat().st_mtime <= binary.stat().st_mtime for p in inputs):
        shutil.copy2(source / 'bin/mediaremote-adapter.pl', target / 'mediaremote-adapter.pl')
        return framework
    if target.exists(): shutil.rmtree(target)
    (version / 'Resources').mkdir(parents=True)
    sources = sorted(str(p) for folder in ('src/adapter', 'src/utility') for p in (source / folder).glob('*.m'))
    sources.append(str(source / 'src/private/MediaRemote.m'))
    subprocess.run(['xcrun', 'clang', '-arch', platform.machine(), '-mmacosx-version-min=14.0', '-dynamiclib', '-fobjc-arc',
                    '-fvisibility=default', '-O2', '-I', str(source / 'include'), '-I', str(source / 'src')] + sources
                   + ['-framework', 'Foundation', '-framework', 'AppKit', '-framework', 'UniformTypeIdentifiers',
                      '-install_name', '@rpath/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter', '-o', str(binary)],
                   check=True, stdout=log, stderr=log)
    (version / 'Resources/Info.plist').write_bytes(plistlib.dumps({
        'CFBundleExecutable': 'MediaRemoteAdapter', 'CFBundleIdentifier': 'local.angel.deepwork.mediaremote-adapter',
        'CFBundleName': 'MediaRemoteAdapter', 'CFBundlePackageType': 'FMWK', 'CFBundleVersion': '1',
        'CFBundleShortVersionString': '1.0'}))
    (framework / 'Versions/Current').symlink_to('A')
    (framework / 'MediaRemoteAdapter').symlink_to('Versions/Current/MediaRemoteAdapter')
    (framework / 'Resources').symlink_to('Versions/Current/Resources')
    subprocess.run(['codesign', '--force', '--sign', identity, str(framework)], check=True, stdout=log, stderr=log)
    shutil.copy2(source / 'bin/mediaremote-adapter.pl', target / 'mediaremote-adapter.pl')
    return framework


def power_watcher(project, macos, identity, log=None):
    """The lid-closed dead-man lock watcher: plain C, no frameworks on its lock path (smallest footprint)."""
    target = macos / 'deepwork-power-watcher'
    subprocess.run(['xcrun', 'clang', '-arch', platform.machine(), '-mmacosx-version-min=14.0', '-O2', '-Wall', '-Werror',
                    str(project / 'native-swift/Power/Adapter/watcher/power-watcher.c'), '-o', str(target)],
                   check=True, stdout=log, stderr=log)
    subprocess.run(['codesign', '--force', '--options', 'runtime', '--sign', identity, str(target)], check=True, stdout=log, stderr=log)
    return target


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
