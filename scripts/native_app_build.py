"""Packages and signs the app: the Swift modules DesktopComposition needs, the power watcher and the icon."""
import argparse
import datetime
import os
from pathlib import Path
import platform
import plistlib
import re
import shutil
import subprocess
import tempfile
from swift_targets import TARGET, build_modules, linking, load, ordered
from app_icon import ICON_SOURCE_KEY, ensure_icon, icon_source_hash
import release_info
import sparkle


# Kept outside the checkouts: `scripts/cloud_profile.py` leaves it here and it lasts a year.
PROFILE = Path.home() / '.config/deep-work/DeepWork.provisionprofile'
TEAM, BUNDLE_ID = 'P8S62G64UF', 'local.angel.deepwork'


def cloud_entitlements(project, profile):
    """What to sign with, checked against the profile: with something it does not allow, macOS kills the app on opening."""
    allowed = plistlib.loads(subprocess.check_output(['security', 'cms', '-D', '-i', str(profile)], stderr=subprocess.DEVNULL))
    wanted = {'com.apple.application-identifier': f'{TEAM}.{BUNDLE_ID}', 'com.apple.developer.team-identifier': TEAM,
              **plistlib.loads((project / 'native-entry/Cloud.entitlements').read_bytes())}
    if allowed['ExpirationDate'] < datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None) + datetime.timedelta(days=30):
        raise RuntimeError(f'the iCloud profile expires on {allowed["ExpirationDate"]:%d/%m/%Y}: run scripts/cloud_profile.py')
    for key, value in wanted.items():
        granted = allowed['Entitlements'].get(key)
        granted = granted if isinstance(granted, list) else [granted]
        if '*' not in granted and any(one not in granted for one in (value if isinstance(value, list) else [value])):
            raise RuntimeError(f'the iCloud profile does not allow {key}: run scripts/cloud_profile.py')
    return wanted


def ai_door(project, resources):
    """The MCP server travels with the app it talks to: same version, and a path no branch of a checkout can break."""
    for name in ('mcp/deep-work-mcp', 'mcp/server.py', 'mcp/tools.py', 'mcp/fuera/puente.py', 't3/dwt3/__init__.py', 't3/dwt3/control.py'):
        (resources / name).parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(project / 'integrations' / name, resources / name)


def package(project, app, identity, log=None, profile=None):
    project, app = Path(project), Path(app)
    names = ordered(load(project), ['DesktopComposition'])
    output = build_modules(project, ['DesktopComposition'], release=True, log=log)
    contents = app / 'Contents'
    for name in ('MacOS', 'Resources'):
        (contents / name).mkdir(parents=True, exist_ok=True)
    # Only a published build updates itself: those are signed without iCloud, and one over Ángel's own app would cut its sync.
    updates = profile is None and bool(release_info.public_key(project))
    subprocess.run(['xcrun', 'swiftc', '-O', '-target', TARGET, '-I', str(output), *linking(output, names, release=True),
                    *(['-D', 'UPDATES', *sparkle.compile_flags(), '-Xlinker', '-rpath', '-Xlinker', '@executable_path/../Frameworks'] if updates else []),
                    *sorted(str(path) for path in (project / 'native-entry').glob('*.swift')), '-o', str(contents / 'MacOS/DeepWork')], check=True, stdout=log, stderr=log)
    # A bundle reused from an older build keeps nothing that is no longer part of the app; Sparkle is its only library.
    shutil.rmtree(contents / 'Frameworks', ignore_errors=True)
    if updates: sparkle.embed(app, identity, log)
    resources = contents / 'Resources'
    for stale in resources.iterdir():
        if stale.name != 'AppIcon.icns': shutil.rmtree(stale) if stale.is_dir() else stale.unlink()
    power_watcher(project, contents / 'MacOS', identity, log)
    icon = ensure_icon(project, log)
    shutil.copy2(icon, resources / icon.name)
    ai_door(project, resources)
    cloud = cloud_entitlements(project, profile) if profile else None
    version = release_info.info(project)
    if not updates: version = {key: version[key] for key in ('CFBundleVersion', 'CFBundleShortVersionString')}
    (contents / 'Info.plist').write_bytes(plistlib.dumps({
        **({'DeepWorkCloudContainer': cloud['com.apple.developer.icloud-container-identifiers'][0]} if cloud else {}),
        'CFBundleExecutable': 'DeepWork', 'CFBundleIdentifier': 'local.angel.deepwork',
        'CFBundleName': 'Deep Work', 'CFBundleDisplayName': 'Deep Work', 'CFBundleIconFile': 'AppIcon',
        'CFBundlePackageType': 'APPL', **version,
        'LSMinimumSystemVersion': '27.0', 'NSHighResolutionCapable': True,
        'NSSupportsAutomaticTermination': False, ICON_SOURCE_KEY: icon_source_hash(project),
        'NSAppleEventsUsageDescription': 'Deep Work guarda con la tarea la página, el correo o el archivo que tienes delante al apuntarla.',
        'NSMicrophoneUsageDescription': 'Deep Work escribe lo que dices al apuntar. Se convierte en texto en este Mac y el sonido no se guarda.',
        'NSCalendarsFullAccessUsageDescription': 'Deep Work guarda las sesiones en el calendario que elijas y elimina su evento cuando borras una sesión.',
        'NSRemindersFullAccessUsageDescription': 'Deep Work muestra las tareas de tu lista «Deep Work» de Recordatorios y las marca como hechas cuando las completas.',
        'NSRemindersUsageDescription': 'Deep Work muestra las tareas de tu lista «Deep Work» de Recordatorios y las marca como hechas cuando las completas.'}))
    embedded = contents / 'embedded.provisionprofile'
    embedded.unlink(missing_ok=True)
    with tempfile.NamedTemporaryFile(suffix='.plist') as entitlements:
        if cloud:
            shutil.copyfile(profile, embedded)
            entitlements.write(plistlib.dumps(cloud)); entitlements.flush()
        subprocess.run(['codesign', '--force', '--sign', identity, *(['--entitlements', entitlements.name] if cloud else []), str(app)],
                       check=True, stdout=log, stderr=log)
    subprocess.run(['codesign', '--verify', '--deep', '--strict', str(app)], check=True, stdout=log, stderr=log)
    return app


def power_watcher(project, macos, identity, log=None):
    """The lid-closed dead-man lock watcher: plain C, no frameworks on its lock path (smallest footprint)."""
    target = macos / 'deepwork-power-watcher'
    subprocess.run(['xcrun', 'clang', '-arch', platform.machine(), '-mmacosx-version-min=27.0', '-O2', '-Wall', '-Werror',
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
            os.environ.get('DEEPWORK_SIGN_IDENTITY') or development_identity(),
            profile=PROFILE if PROFILE.exists() else None)
