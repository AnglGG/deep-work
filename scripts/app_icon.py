"""Build the existing authored icon once, without launching the product."""
from pathlib import Path
import subprocess


def ensure_icon(project, log=None):
    root = Path(project) / 'build'
    icon = root / 'AppIcon.icns'
    source = Path(project) / 'scripts/icon.swift'
    if icon.exists() and icon.stat().st_mtime >= source.stat().st_mtime: return icon
    images = root / 'AppIcon.iconset'
    images.mkdir(parents=True, exist_ok=True)
    original = root / 'icon.png'
    subprocess.run(['xcrun', 'swift', str(source), str(original)],
                   check=True, stdout=log, stderr=log)
    for size in (16, 32, 128, 256, 512):
        for factor, suffix in ((1, ''), (2, '@2x')):
            subprocess.run(['sips', '-z', str(size * factor), str(size * factor), str(original),
                            '--out', str(images / f'icon_{size}x{size}{suffix}.png')],
                           check=True, stdout=log, stderr=log)
    subprocess.run(['iconutil', '-c', 'icns', str(images)], check=True, stdout=log, stderr=log)
    return icon
