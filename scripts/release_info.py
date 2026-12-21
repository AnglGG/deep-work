"""Version and update keys written into Info.plist (stdlib only).

CFBundleVersion is monotonic: the number of commits reachable from HEAD (main only grows; a tag is cut
from a commit already on main, so a stable build has the same number as the nightly of that commit).
CI passes DEEPWORK_BUILD_NUMBER / DEEPWORK_SHORT_VERSION / DEEPWORK_CHANNEL explicitly.

Updates stay off unless a public EdDSA key is known (scripts/sparkle-public-key.txt or
DEEPWORK_SPARKLE_PUBLIC_KEY): a build without one never checks a feed.
"""
import os
from pathlib import Path
import subprocess

MARKETING_VERSION = '0.2.0'
BUNDLE_ID = 'local.angel.deepwork'
# Public feed of a releases-only repository (the code repository is private, and Sparkle downloads
# without credentials). Pending Ángel's choice: see docs/RELEASES.md.
FEED_URL = 'https://github.com/AnglGG/deep-work-releases/releases/download/appcast/appcast.xml'
CHANNELS = ('stable', 'nightly')
UPDATES_BUNDLE_KEY = 'DeepWorkUpdatesBundle'
CHANNEL_KEY = 'DeepWorkUpdateChannel'


def build_number(project):
    if os.environ.get('DEEPWORK_BUILD_NUMBER'): return str(int(os.environ['DEEPWORK_BUILD_NUMBER']))
    result = subprocess.run(['git', '-C', str(project), 'rev-list', '--count', 'HEAD'], capture_output=True, text=True)
    return result.stdout.strip() if result.returncode == 0 and result.stdout.strip().isdigit() else '1'


def short_version(number):
    return os.environ.get('DEEPWORK_SHORT_VERSION') or f'{MARKETING_VERSION}-dev.{number}'


def public_key(project):
    if os.environ.get('DEEPWORK_SPARKLE_PUBLIC_KEY'): return os.environ['DEEPWORK_SPARKLE_PUBLIC_KEY'].strip()
    path = Path(project) / 'scripts/sparkle-public-key.txt'
    return path.read_text().strip() if path.is_file() else ''


def info(project, bundle_id=BUNDLE_ID):
    """Info.plist entries for version and Sparkle. `bundle_id` is the only bundle allowed to update itself:
    verification copies rewrite CFBundleIdentifier, so their updater stays off."""
    number = build_number(project)
    channel = os.environ.get('DEEPWORK_CHANNEL', 'nightly')
    if channel not in CHANNELS: raise ValueError(f'DEEPWORK_CHANNEL={channel!r}: expected one of {CHANNELS}')
    entries = {'CFBundleVersion': number, 'CFBundleShortVersionString': short_version(number), CHANNEL_KEY: channel}
    key = public_key(project)
    if not key: return entries
    return entries | {
        UPDATES_BUNDLE_KEY: bundle_id, 'SUPublicEDKey': key,
        'SUFeedURL': os.environ.get('DEEPWORK_FEED_URL') or FEED_URL,
        # Download in the background and install when the app quits; never a prompt to relaunch.
        'SUEnableAutomaticChecks': True, 'SUAutomaticallyUpdate': True, 'SUAllowsAutomaticUpdates': True,
        'SUScheduledCheckInterval': 3600, 'SURequireSignedFeed': True, 'SUVerifyUpdateBeforeExtraction': True,
        'SUEnableSystemProfiling': False,
    }
