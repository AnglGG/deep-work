"""Behavioral checks for freshness, impact selection and scheduling; no GUI."""
import plistlib
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

PROJECT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(PROJECT / 'verification'), str(PROJECT / 'scripts')]
from runner import execute_groups, isolated_bundle, run, validate_report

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
            with patch('runner.run', side_effect=signed_background_bundle):
                binary = isolated_bundle(target, 'appearance', source)
            self.assertEqual(len(calls), 2)
            self.assertEqual(binary, target / 'Deep Work.app/Contents/MacOS/DeepWork')
            self.assertEqual(plistlib.loads(plist.read_bytes()), original)

