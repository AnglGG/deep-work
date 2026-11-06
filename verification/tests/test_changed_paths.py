"""Behavioral checks for freshness, impact selection and scheduling; no GUI."""
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

PROJECT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(PROJECT / 'verification'), str(PROJECT / 'scripts')]

from changed_paths import changed_paths

class TestChangedPaths(unittest.TestCase):
    def test_shouldIncludeAllGitStates_whenSelectingChangedPaths(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            def git(*args): subprocess.run(['git', *args], cwd=root, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            git('init', '-b', 'main')
            git('config', 'user.name', 'Test')
            git('config', 'user.email', 'test@example.com')
            (root / 'deleted.js').write_text('old')
            (root / 'staged.js').write_text('old')
            git('add', '.')
            git('commit', '-m', 'base')
            git('switch', '-c', 'feature')
            (root / 'committed.js').write_text('branch')
            git('add', '.')
            git('commit', '-m', 'branch')
            (root / 'staged.js').write_text('new')
            git('add', '.')
            (root / 'deleted.js').unlink()
            (root / 'untracked.js').write_text('new')
            self.assertEqual(changed_paths(root), ['committed.js', 'deleted.js', 'staged.js', 'untracked.js'])
            self.assertEqual(changed_paths(root, working_tree=True), ['deleted.js', 'staged.js', 'untracked.js'])

