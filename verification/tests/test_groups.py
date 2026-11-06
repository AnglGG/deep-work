"""Behavioral checks for freshness, impact selection and scheduling; no GUI."""
from pathlib import Path
import sys
import unittest

PROJECT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(PROJECT / 'verification'), str(PROJECT / 'scripts')]
from groups import affected_groups

class TestGroups(unittest.TestCase):
    def test_shouldSelectDialConsumers_whenDialChanges(self):
        for name in ('duration-dial.js', 'duration-dial-view.js', 'dial-renderer.js'):
            groups = affected_groups(['web/session/' + name])
            self.assertIn('premium-dial', groups)
            self.assertIn('stopwatch', groups)
            self.assertNotIn('youtube-shuffle', groups)
            self.assertNotIn('native-audio', groups)

    def test_shouldExpandSharedChanges_whenSelectingGroups(self):
        self.assertEqual(affected_groups(['docs/TESTING.md']), ['unit'])
        self.assertEqual(affected_groups(['web/session/tests/session.test.js']), ['unit'])
        self.assertIn('premium-dial', affected_groups(['web/session/duration-dial-view.js']))
        self.assertIn('native-audio', affected_groups(['native/Audio/audio.swift']))
        for path in ['web/shared/protocol.js', 'native/Protocol/BridgeProtocol.swift', 'web/main.js', 'verification/runner.py', 'web/sound/tests/scenarios/youtube-stub.js', 'new-unknown-file']:
            self.assertIn('core', affected_groups([path]))
            self.assertIn('notch-snapshots', affected_groups([path]))
        self.assertEqual(affected_groups(['web/sound/tests/scenarios/youtube-restore.js']), ['unit', 'youtube'])

