"""Sparkle 2 (auto-updates): pinned download, embedding in the bundle and the Info.plist keys.

The framework is not vendored: the release tarball is downloaded once, checked against SPARKLE_SHA256 and
kept in a per-user cache shared by every worktree and verification copy (no download per run).
"""
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import urllib.request

SPARKLE_VERSION = '2.10.1'
SPARKLE_SHA256 = '1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27'
SPARKLE_URL = (f'https://github.com/sparkle-project/Sparkle/releases/download/{SPARKLE_VERSION}/'
               f'Sparkle-{SPARKLE_VERSION}.tar.xz')
CACHE = Path.home() / 'Library/Caches/local.angel.deepwork.build'


def sparkle_dir():
    return Path(os.environ.get('DEEPWORK_SPARKLE_DIR') or CACHE / f'sparkle-{SPARKLE_VERSION}')


def ensure_sparkle(log=None):
    """Sparkle.framework and bin/ (sign_update, BinaryDelta…) for the pinned version."""
    target = sparkle_dir()
    if (target / 'Sparkle.framework').is_dir() and (target / 'bin/sign_update').is_file(): return target
    target.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=target.parent) as work:
        archive = Path(work) / 'sparkle.tar.xz'
        with urllib.request.urlopen(SPARKLE_URL, timeout=120) as response, archive.open('wb') as output:
            shutil.copyfileobj(response, output)
        digest = hashlib.sha256(archive.read_bytes()).hexdigest()
        if digest != SPARKLE_SHA256:
            raise RuntimeError(f'Sparkle {SPARKLE_VERSION}: sha256 {digest} != {SPARKLE_SHA256}')
        extracted = Path(work) / 'x'
        extracted.mkdir()
        subprocess.run(['tar', '-xf', str(archive), '-C', str(extracted)], check=True, stdout=log, stderr=log)
        try:
            os.rename(extracted, target)  # atomic; a concurrent build that won the race keeps its copy
        except OSError:
            if not (target / 'Sparkle.framework').is_dir(): raise
    return target


def embed(app, identity, log=None):
    """Copy Sparkle.framework into the bundle and sign its helpers inside-out.

    Deep Work is not sandboxed, so the XPC services (needed only by sandboxed hosts) are left out.
    """
    source = ensure_sparkle(log) / 'Sparkle.framework'
    target = Path(app) / 'Contents/Frameworks/Sparkle.framework'
    if target.exists(): shutil.rmtree(target)
    shutil.copytree(source, target, symlinks=True)
    shutil.rmtree(target / 'Versions/B/XPCServices', ignore_errors=True)
    if (target / 'XPCServices').is_symlink(): (target / 'XPCServices').unlink()
    for nested in ('Versions/B/Autoupdate', 'Versions/B/Updater.app', '.'):
        subprocess.run(['codesign', '--force', '--sign', identity, '--options', 'runtime', str(target / nested)],
                       check=True, stdout=log, stderr=log)
    return target


def compile_flags():
    return ['-F', str(ensure_sparkle()), '-framework', 'Sparkle']
