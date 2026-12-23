"""The turn is given back: a command that hangs is stopped with everything it started."""
import contextlib
import io
import os
from pathlib import Path
import sys
import tempfile
import time
import unittest

PROJECT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(PROJECT / 'scripts'))
from turno import run


def alive(pid):
    try: os.kill(pid, 0)
    except ProcessLookupError: return False
    return True


class TestTurn(unittest.TestCase):
    def test_a_command_that_ends_keeps_its_exit_code(self):
        self.assertEqual(run(['sh', '-c', 'exit 7'], 5), 7)

    def test_one_that_hangs_is_stopped_with_its_children_even_if_they_ignore_the_first_notice(self):
        with tempfile.TemporaryDirectory() as folder, contextlib.redirect_stderr(io.StringIO()):
            pid = Path(folder) / 'pid'
            self.assertEqual(run(['sh', '-c', f'(trap "" TERM; sh -c "echo \\$PPID" > {pid}; while :; do sleep 0.05; done) & wait'], 0.3, grace=0.1), 124)
            child = int(pid.read_text())
            for _ in range(20):
                if not alive(child): break
                time.sleep(0.02)
            self.assertFalse(alive(child))


if __name__ == '__main__': unittest.main()
