"""Behavioral checks for freshness, impact selection and scheduling; no GUI."""
import plistlib
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

PROJECT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(PROJECT / 'verification'), str(PROJECT / 'scripts')]
from runner import execute_groups, isolated_bundle, run, validate_report, verification_bundle_id
import bundles

class TestIsolatedBundle(unittest.TestCase):
    def test_shouldKeepBundleHidden_whenSigningIsRequested(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / 'source.app'
            (source / 'Contents').mkdir(parents=True)
            original = {'CFBundleIdentifier': 'local.angel.deepwork'}
            plist = source / 'Contents/Info.plist'
            plist.write_bytes(plistlib.dumps(original))
            calls = []
            def signed_background_bundle(*args, **kwargs):
                copied = plistlib.loads((Path(args[-1]) / 'Contents/Info.plist').read_bytes())
                self.assertIs(copied.get('LSBackgroundOnly'), True)
                self.assertNotEqual(copied['CFBundleIdentifier'], original['CFBundleIdentifier'])
                calls.append(args)
            target = root / 'appearance'
            target.mkdir()
            apps = root / 'runtime/apps'
            with patch('runner.run', side_effect=signed_background_bundle), patch('bundles.RUNTIME', root / 'runtime'), \
                    patch('bundles.APPS', apps), patch('bundles.subprocess.run') as system:
                binary = isolated_bundle(target, 'appearance', source)
                again = isolated_bundle(target, 'appearance', source)
            self.assertEqual(len(calls), 4)
            # One fixed bundle per group, replaced on each use (its old registration dropped first), never one per run.
            self.assertEqual(binary, apps / 'appearance/Deep Work.app/Contents/MacOS/DeepWork')
            self.assertEqual(again, binary)
            self.assertTrue((root / 'runtime/.metadata_never_index').exists())
            unregistered = [c.args[0] for c in system.call_args_list if c.args[0][0].endswith('lsregister')]
            self.assertEqual(unregistered, [[bundles.LSREGISTER, '-u', str(apps / 'appearance/Deep Work.app')]])
            identifier = plistlib.loads((apps / 'appearance/Deep Work.app/Contents/Info.plist').read_bytes())['CFBundleIdentifier']
            self.assertEqual(identifier, verification_bundle_id('appearance'))
            with patch('bundles.subprocess.run') as system:
                bundles.discard(apps)
            self.assertFalse(apps.exists())
            self.assertEqual(system.call_args.args[0], [bundles.LSREGISTER, '-u', str(apps / 'appearance/Deep Work.app')])
            self.assertEqual(plistlib.loads(plist.read_bytes()), original)

