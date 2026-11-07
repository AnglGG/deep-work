"""Behavioral checks for freshness, impact selection and scheduling; no GUI."""
import fcntl
from pathlib import Path
import subprocess
import sys
import unittest

PROJECT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(PROJECT / 'verification'), str(PROJECT / 'scripts')]
from runner import execute_groups, isolated_bundle, run, validate_report

class TestRunner(unittest.TestCase):
    def test_shouldStopChild_whenDeadlineExpires(self):
        with self.assertRaises(subprocess.TimeoutExpired):
            run(sys.executable, '-c', 'import time; time.sleep(60)', timeout=0.02)

    def test_shouldRejectSecondRunner_whenLockIsHeld(self):
        (PROJECT / 'build').mkdir(exist_ok=True)
        with (PROJECT / 'build/.verification-run.lock').open('w') as lock:
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                self.skipTest('El runner está usando este checkout; la suite congelada comprueba el lock sin competir.')
            result = subprocess.run([sys.executable, str(PROJECT / 'verification/runner.py'), 'unit'],
                                    capture_output=True, text=True, timeout=5)
        self.assertEqual(result.returncode, 1)
        self.assertIn('verificación en curso', result.stderr)
        self.assertNotIn('Evidencias:', result.stdout)

    def test_shouldRejectInvalidOptions_whenRunnerStarts(self):
        for args in [('missing-group',), ('--jobs', '0'), ('--repeat', '0')]:
            result = subprocess.run([sys.executable, str(PROJECT / 'verification/runner.py'), *args],
                                    capture_output=True, text=True)
            self.assertEqual(result.returncode, 2)
            self.assertNotIn('Evidencias:', result.stdout)

