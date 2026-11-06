"""Behavioral checks for freshness, impact selection and scheduling; no GUI."""
import os
from pathlib import Path
import sys
import tempfile
import unittest

PROJECT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(PROJECT / 'verification'), str(PROJECT / 'scripts')]
from build_state import build_action, fingerprints

class TestBuildState(unittest.TestCase):
    def test_shouldDetectContentChanges_whenTimestampsAreUnchanged(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for name in ('native', 'web', 'music', 'scripts'): (root / name).mkdir()
            native = root / 'native/main.swift'
            native.write_text('original')
            web = root / 'web/main.js'
            web.write_text('original')
            before = fingerprints(root)
            self.assertEqual(build_action(before, before, True), 'reuse')
            original_stat = web.stat()
            web.write_text('changed')
            os.utime(web, ns=(original_stat.st_atime_ns, original_stat.st_mtime_ns))
            after_web = fingerprints(root)
            self.assertEqual(build_action(after_web, before, True), 'resources')
            native.write_text('changed')
            self.assertEqual(build_action(fingerprints(root), after_web, True), 'compile')
            native.unlink()
            self.assertEqual(build_action(fingerprints(root), after_web, True), 'compile')
            self.assertEqual(build_action(before, {}, True), 'compile')
            self.assertEqual(build_action(before, before, False), 'compile')

