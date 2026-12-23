"""Build the approved authored icon once, without launching the product.

The icon is pinned: `icon.swift` must hash to APPROVED_ICON_SOURCE or the build stops, so a branch
carrying an older drawing can never package (and install) the old icon again. To change the icon on
purpose, edit `icon.swift` and update APPROVED_ICON_SOURCE in the same commit.
"""
import hashlib
from pathlib import Path
import subprocess

# Approved drawing (22/12/2026): black body, the day in three blocks, the middle one lit.
APPROVED_ICON_SOURCE = '7ec2c5abead6ae7e92d03777e91dc7d6ba1cc6d918ab6d8ce6ac6a08d60005c1'
ICON_SOURCE_KEY = 'DeepWorkIconSource'


class IconNotApproved(RuntimeError):
    pass


def icon_source_hash(project):
    return hashlib.sha256((Path(project) / 'scripts/icon.swift').read_bytes()).hexdigest()


def approved_icon_source(project):
    digest = icon_source_hash(project)
    if digest != APPROVED_ICON_SOURCE:
        raise IconNotApproved(
            f'scripts/icon.swift ({digest[:12]}) is not the approved icon ({APPROVED_ICON_SOURCE[:12]}). '
            'Rebase on main; to change the icon on purpose, update APPROVED_ICON_SOURCE in scripts/app_icon.py.')
    return digest


def ensure_icon(project, log=None):
    """Regenerates by content, not mtime: build/AppIcon.icns is reused only when it came from this exact source."""
    digest = approved_icon_source(project)
    root = Path(project) / 'build'
    icon = root / 'AppIcon.icns'
    stamp = root / 'AppIcon.source'
    if icon.exists() and stamp.exists() and stamp.read_text().strip() == digest: return icon
    images = root / 'AppIcon.iconset'
    images.mkdir(parents=True, exist_ok=True)
    original = root / 'icon.png'
    subprocess.run(['xcrun', 'swift', str(Path(project) / 'scripts/icon.swift'), str(original)],
                   check=True, stdout=log, stderr=log)
    for size in (16, 32, 128, 256, 512):
        for factor, suffix in ((1, ''), (2, '@2x')):
            subprocess.run(['sips', '-z', str(size * factor), str(size * factor), str(original),
                            '--out', str(images / f'icon_{size}x{size}{suffix}.png')],
                           check=True, stdout=log, stderr=log)
    subprocess.run(['iconutil', '-c', 'icns', str(images)], check=True, stdout=log, stderr=log)
    stamp.write_text(digest + '\n')
    return icon
