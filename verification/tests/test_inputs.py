"""Behavioral checks for freshness, impact selection and scheduling; no GUI."""
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

PROJECT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(PROJECT / 'verification'), str(PROJECT / 'scripts')]
from inputs import capture, inventory

class TestInputs(unittest.TestCase):
    def test_shouldRunFrozenScript_whenWorktreeChanges(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory) / 'project'
            frozen = Path(directory) / 'snapshot'
            (root / 'verification').mkdir(parents=True)
            script = root / 'verification/probe.py'
            script.write_text('print("captured")')
            evidence = root / 'verification/RESULTS.md'
            evidence.write_text('previous run')
            before = capture(root, frozen)
            evidence.write_text('current run')
            self.assertEqual(inventory(root), before)
            self.assertFalse((frozen / 'verification/RESULTS.md').exists())
            script.write_text('raise RuntimeError("later edit")')
            (root / 'verification/new.py').write_text('new input')
            result = subprocess.check_output([sys.executable, str(frozen / 'verification/probe.py')], text=True)
            self.assertEqual(result.strip(), 'captured')
            self.assertEqual(inventory(frozen), before)
            self.assertNotEqual(inventory(root), before)

