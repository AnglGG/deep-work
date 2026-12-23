"""`build/visor/Visor.app`: the app's debug modules with `scripts/visor`, in a bundle that speaks Spanish as the real one."""
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys

PROJECT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(PROJECT / 'scripts'))
from swift_targets import build_harness, load, ordered

binary = build_harness(PROJECT, 'DesktopComposition', {'group': 'visor', 'harness': 'scripts/visor', 'shows': True})
folder = PROJECT / 'build/visor'
contents = folder / 'Visor.app/Contents'
shutil.rmtree(folder, ignore_errors=True)
(contents / 'MacOS').mkdir(parents=True)
shutil.copy2(binary, contents / 'MacOS/Visor')
for name in ordered(load(PROJECT), ['DesktopComposition']): shutil.copy2(binary.parents[1] / f'lib{name}.dylib', contents / f'lib{name}.dylib')
(contents / 'Info.plist').write_bytes(plistlib.dumps({
    'CFBundleExecutable': 'Visor', 'CFBundleIdentifier': 'local.angel.deepwork.visor', 'CFBundleName': 'Deep Work', 'CFBundlePackageType': 'APPL',
    'CFBundleDevelopmentRegion': 'es', 'CFBundleLocalizations': ['es'], 'LSMinimumSystemVersion': '27.0', 'NSHighResolutionCapable': True}))
subprocess.run(['xcrun', 'clang', '-fobjc-arc', '-framework', 'Cocoa', '-Wl,-undefined,dynamic_lookup', str(PROJECT / 'scripts/visor/display.m'), '-o', str(folder / 'display')], check=True)
print(contents.parent)
