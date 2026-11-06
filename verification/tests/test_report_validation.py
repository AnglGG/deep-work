"""Behavioral checks for freshness, impact selection and scheduling; no GUI."""
import json
from pathlib import Path
import sys
import tempfile
import unittest

PROJECT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(PROJECT / 'verification'), str(PROJECT / 'scripts')]
from runner import execute_groups, isolated_bundle, run, validate_report

class TestReportValidation(unittest.TestCase):
    def test_shouldValidateTheme_whenReportHasFixedAppearance(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'appearance-choice.json'
            report = {'passed': True, 'checks': [{'name': 'switch preserves session', 'passed': True}],
                      'verification': {'becameActive': False}, 'menuBar': {'isVisible': False},
                      'nativeAudio': {'outputMuted': True, 'outputGain': 0}}
            path.write_text(json.dumps(report))
            self.assertEqual(validate_report(path, 'appearance-choice', 'light'), 1)
            report['theme'] = 'dark'; path.write_text(json.dumps(report))
            with self.assertRaises(AssertionError):
                validate_report(path, 'youtube-appearance', 'light')
            self.assertEqual(validate_report(path, 'youtube-appearance', 'dark'), 1)

