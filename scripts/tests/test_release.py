"""Release tooling without network or signing keys: Ed25519 check, appcast items, pruning, deltas."""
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
    def feed_with(self, root, versions):
        feed = release.empty_feed()
        for version in versions:
            app, archive = fake_app(root, version, f'0.2.{version}')
            release.add_item(feed, app=app, archive=archive, url=f'https://example.invalid/{version}.zip',
                             signer=FakeSigner())
        return feed

    def test_items_have_no_channel_and_newest_first(self):
        with tempfile.TemporaryDirectory() as directory:
            feed = self.feed_with(Path(directory), [700, 701])
            self.assertTrue(all(item.find(release.s('channel')) is None for item in release.items(feed)))
            self.assertEqual([release.item_version(i) for i in release.items(feed)], [701, 700])
            enclosure = release.items(feed)[0].find('enclosure')
            self.assertEqual(enclosure.get('length'), '701')
            self.assertEqual(enclosure.get(release.s('edSignature')), 'c2ln')

    def test_keeps_only_the_newest_releases(self):
        with tempfile.TemporaryDirectory() as directory:
            feed = self.feed_with(Path(directory), [100 + n for n in range(release.KEEP + 3)])
            versions = [release.item_version(i) for i in release.items(feed)]
            self.assertEqual(len(versions), release.KEEP)
            self.assertEqual(versions[0], 100 + release.KEEP + 2)
            self.assertNotIn(102, versions)

    def test_same_version_is_replaced(self):
        with tempfile.TemporaryDirectory() as directory:
            feed = self.feed_with(Path(directory), [700, 700, 701])
            self.assertEqual(len(release.items(feed)), 2)

    def test_delta_source_is_the_previous_release(self):
        with tempfile.TemporaryDirectory() as directory:
            feed = self.feed_with(Path(directory), [700, 705])
            self.assertEqual(release.item_version(release.previous_item(feed, 710)), 705)
            self.assertEqual(release.item_version(release.previous_item(feed, 705)), 700)
            self.assertIsNone(release.previous_item(feed, 700))

    def test_installer_picks_the_newest(self):
        with tempfile.TemporaryDirectory() as directory:
            feed = self.feed_with(Path(directory), [705, 700])
            self.assertEqual(release.item_version(install.newest(ET.tostring(feed.getroot()))), 705)

    def test_only_an_app_that_knows_the_order_runs_when_installed(self):
        with tempfile.TemporaryDirectory() as directory:
            app = Path(directory) / 'Deep Work.app'; program = app / 'Contents/MacOS/DeepWork'; ran = Path(directory) / 'ran'
            program.parent.mkdir(parents=True)
            def write(text): program.write_text('#!/bin/sh\n' + text); program.chmod(0o755)
            write(f'echo "$1" > "{ran}"\n')
            self.assertIn('when it is opened', install.first_run(app)); self.assertFalse(ran.exists())
            write(f'[ "$1" = {install.CHECK_ONLY} ] && echo "$1" > "{ran}"\n')
            self.assertEqual(install.first_run(app), 'macOS has checked it'); self.assertEqual(ran.read_text().strip(), install.CHECK_ONLY)
            # That it fails does not undo an install that is good.
            write(f'exit 3 # {install.CHECK_ONLY}\n'); self.assertIn('(3)', install.first_run(app))
            self.assertIn(install.CHECK_ONLY, (PROJECT / 'native-entry/main.swift').read_text())


if __name__ == '__main__':
    unittest.main()
