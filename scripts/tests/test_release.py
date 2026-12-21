"""Release tooling without network or signing keys: Ed25519 check, appcast items, channels, pruning."""
from pathlib import Path
import os
import plistlib
import sys
import tempfile
import unittest
from unittest import mock
import xml.etree.ElementTree as ET

PROJECT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(PROJECT / 'scripts'))
import ed25519
import install
import release
import release_info
from build_state import build_action, fingerprints

# RFC 8032 §7.1, test 1 (empty message).
PUBLIC = bytes.fromhex('d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a')
SIGNATURE = bytes.fromhex('e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b')


class FakeSigner:
    def file(self, path): return 'c2ln'
    def feed(self, path): pass
    def verify_feed(self, path): return True


def fake_app(root, version, short):
    app = root / f'{version}/Deep Work.app'
    (app / 'Contents').mkdir(parents=True, exist_ok=True)
    (app / 'Contents/Info.plist').write_bytes(plistlib.dumps({'CFBundleVersion': str(version), 'CFBundleShortVersionString': short}))
    archive = root / f'{version}.zip'
    archive.write_bytes(b'x' * version)
    return app, archive


class TestEd25519(unittest.TestCase):
    def test_rfc8032_vector(self):
        self.assertTrue(ed25519.verify(PUBLIC, b'', SIGNATURE))

    def test_rejects_changed_message_or_signature(self):
        self.assertFalse(ed25519.verify(PUBLIC, b'x', SIGNATURE))
        self.assertFalse(ed25519.verify(PUBLIC, b'', SIGNATURE[:-1] + bytes([SIGNATURE[-1] ^ 1])))
        self.assertFalse(ed25519.verify(PUBLIC[:31], b'', SIGNATURE))


class TestAppcast(unittest.TestCase):
    def feed_with(self, root, entries):
        feed = release.empty_feed()
        for version, channel in entries:
            app, archive = fake_app(root, version, f'0.2.0-{channel}.{version}')
            release.add_item(feed, app=app, archive=archive, url=f'https://example.invalid/{version}.zip',
                             channel=channel, signer=FakeSigner())
        return feed

    def test_stable_has_no_channel_and_nightly_is_tagged(self):
        with tempfile.TemporaryDirectory() as directory:
            feed = self.feed_with(Path(directory), [(700, 'stable'), (701, 'nightly')])
            channels = {release.item_version(item): item.find(release.s('channel')) for item in release.items(feed)}
            self.assertIsNone(channels[700])
            self.assertEqual(channels[701].text, 'nightly')
            self.assertEqual([release.item_version(i) for i in release.items(feed)], [701, 700])
            enclosure = release.items(feed)[0].find('enclosure')
            self.assertEqual(enclosure.get('length'), '701')
            self.assertEqual(enclosure.get(release.s('edSignature')), 'c2ln')

    def test_keeps_every_stable_and_the_newest_nightlies(self):
        with tempfile.TemporaryDirectory() as directory:
            entries = [(100, 'stable')] + [(101 + n, 'nightly') for n in range(release.KEEP_NIGHTLY + 3)]
            feed = self.feed_with(Path(directory), entries)
            versions = [release.item_version(i) for i in release.items(feed)]
            self.assertIn(100, versions)
            self.assertEqual(len(versions), release.KEEP_NIGHTLY + 1)
            self.assertNotIn(101, versions)

    def test_same_version_and_channel_is_replaced(self):
        with tempfile.TemporaryDirectory() as directory:
            feed = self.feed_with(Path(directory), [(700, 'nightly'), (700, 'nightly'), (700, 'stable')])
            self.assertEqual(len(release.items(feed)), 2)

    def test_delta_source_follows_the_channel(self):
        with tempfile.TemporaryDirectory() as directory:
            feed = self.feed_with(Path(directory), [(700, 'stable'), (705, 'nightly')])
            self.assertEqual(release.item_version(release.previous_item(feed, 'nightly', 710)), 705)
            self.assertEqual(release.item_version(release.previous_item(feed, 'stable', 710)), 700)
            self.assertIsNone(release.previous_item(feed, 'stable', 700))

    def test_installer_picks_newest_for_channel(self):
        with tempfile.TemporaryDirectory() as directory:
            feed = self.feed_with(Path(directory), [(700, 'stable'), (705, 'nightly')])
            xml = ET.tostring(feed.getroot())
            self.assertEqual(release.item_version(install.newest(xml, 'nightly')), 705)
            self.assertEqual(release.item_version(install.newest(xml, 'stable')), 700)


class TestReleaseInfo(unittest.TestCase):
    def test_updates_stay_off_without_a_public_key(self):
        with tempfile.TemporaryDirectory() as directory, mock.patch.dict(os.environ, {'DEEPWORK_BUILD_NUMBER': '42'}, clear=False):
            os.environ.pop('DEEPWORK_SPARKLE_PUBLIC_KEY', None)
            info = release_info.info(directory)
            self.assertEqual(info['CFBundleVersion'], '42')
            self.assertNotIn('SUFeedURL', info)
            self.assertNotIn(release_info.UPDATES_BUNDLE_KEY, info)

    def test_with_a_key_installs_on_quit_from_a_signed_feed(self):
        with tempfile.TemporaryDirectory() as directory, mock.patch.dict(os.environ, {'DEEPWORK_SPARKLE_PUBLIC_KEY': 'a2V5', 'DEEPWORK_CHANNEL': 'stable'}):
            info = release_info.info(directory)
            self.assertTrue(info['SUAutomaticallyUpdate'] and info['SURequireSignedFeed'])
            self.assertEqual(info[release_info.UPDATES_BUNDLE_KEY], 'local.angel.deepwork')
            self.assertEqual(info[release_info.CHANNEL_KEY], 'stable')

    def test_release_environment_forces_a_build(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for name in ('native', 'web', 'music', 'scripts'): (root / name).mkdir()
            before = fingerprints(root)
            with mock.patch.dict(os.environ, {'DEEPWORK_BUILD_NUMBER': '701'}):
                self.assertEqual(build_action(fingerprints(root), before, True), 'compile')


if __name__ == '__main__':
    unittest.main()
