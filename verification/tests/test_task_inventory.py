from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from task_inventory import task_inventory


class TaskInventoryTests(unittest.TestCase):
    def test_shouldCaptureDirtyAndUntrackedFiles_whenCreatingTaskBaseline(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            subprocess.run(['git', 'init', '-q', str(root)], check=True)
            tracked = root / 'tracked.txt'
            tracked.write_text('original')
            subprocess.run(['git', 'add', 'tracked.txt'], cwd=root, check=True)
            before = task_inventory(root)
            tracked.write_text('dirty')
            (root / 'new.txt').write_text('new')
            after = task_inventory(root)
            self.assertNotEqual(before['tracked.txt'], after['tracked.txt'])
            self.assertIn('new.txt', after)
            tracked.unlink()
            self.assertIsNone(task_inventory(root)['tracked.txt'])
