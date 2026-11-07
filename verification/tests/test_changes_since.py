"""Behavioral checks for freshness, impact selection and scheduling; no GUI."""
from pathlib import Path
import sys
import unittest

PROJECT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(PROJECT / 'verification'), str(PROJECT / 'scripts')]

from changes_since import changes_since

class TestChangesSince(unittest.TestCase):
    def test_shouldIncludeDirtyChanges_whenComparingTaskBaseline(self):
        before = {'already-dirty.js': 'old', 'removed.js': 'exists', 'unchanged.js': 'same'}
        after = {'already-dirty.js': 'new', 'new.js': 'new', 'unchanged.js': 'same'}
        self.assertEqual(changes_since(before, after), ['already-dirty.js', 'new.js', 'removed.js'])
        self.assertEqual(changes_since(before, dict(before)), [])

