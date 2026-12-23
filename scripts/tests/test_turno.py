"""The turn is given back: a command that hangs is stopped with everything it started."""
import collections
import contextlib
import io
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest

PROJECT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(PROJECT / 'scripts'))
from turno import note, run, summary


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

    def test_what_it_worked_on_is_counted_by_kind(self):
        spent = collections.Counter()
        self.assertEqual(run(['sh', '-c', 'sh -c "sleep 0.5; : /checks/uno"'], 5, spent=spent, every=0.1), 0)
        self.assertGreater(spent['pruebas'], 0.1)

    def test_each_turn_leaves_who_how_long_it_waited_and_its_code(self):
        with tempfile.TemporaryDirectory() as folder:
            log = Path(folder) / 'registro/turno.jsonl'
            result = subprocess.run([sys.executable, str(PROJECT / 'scripts/turno.py'), '5', 'sh', '-c', 'exit 7'], cwd=folder,
                                    env={**os.environ, 'TURNO_LOG': str(log), 'TURNO_DESDE': str(time.time() - 60)})
            line = json.loads(log.read_text())
            self.assertEqual((result.returncode, line['codigo'], line['orden'], line['carpeta']), (7, 7, 'sh -c exit 7', Path(folder).name))
            self.assertTrue(60 <= line['espera'] < 70 and line['trabajo'] < 5)
            self.assertEqual(log.stat().st_mode & 0o777, 0o600)

    def test_a_register_that_cannot_be_written_does_not_stop_the_turn(self):
        note({'fin': 1}, Path('/dev/null/registro'))

    def test_the_summary_says_where_the_time_went(self):
        lines = [{'fin': 1000, 'espera': 600, 'trabajo': 300, 'en': {'compilar': 60, 'pruebas': 240}, 'carpeta': 'uno'},
                 {'fin': 1600, 'espera': 60, 'trabajo': 300, 'en': {'simulador': 300}, 'carpeta': 'dos'}, {'fin': 1, 'espera': 0, 'trabajo': 1, 'en': {}, 'carpeta': 'viejo'}]
        text = summary(lines, 1600, 0.25)
        self.assertIn('2 turnos, 10 min de trabajo (ocupado el 67 %) · espera: mediana 5.5 min, peor 10.0', text)
        self.assertLess(text.index('simulador'), text.index('compilar'))
        self.assertNotIn('viejo', text)


if __name__ == '__main__': unittest.main()
