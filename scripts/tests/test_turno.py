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
from unittest import mock

PROJECT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(PROJECT / 'scripts'))
import turno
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
                                    env={**os.environ, 'TURNO_LOG': str(log), 'TURNO_CARPETA': folder, 'TURNO_DESDE': str(time.time() - 60)})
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


class TestLanes(unittest.TestCase):
    MAC, PHONE, ALONE = ({'phone': False, 'alone': False}, {'phone': True, 'alone': False}, {'phone': False, 'alone': True})

    def setUp(self):
        folder = tempfile.TemporaryDirectory(); self.addCleanup(folder.cleanup)
        patch = mock.patch.object(turno, 'FOLDER', Path(folder.name)); patch.start(); self.addCleanup(patch.stop)
        self.held = []; self.addCleanup(lambda: [self.leave(each) for each in list(self.held)])

    def go(self, own, before=(), room=True):
        locks = turno.grant(own, list(before), lambda: room)
        if locks: self.held.append(locks)
        return locks

    def leave(self, locks):
        for file in locks: file.close()
        self.held.remove(locks)

    def test_two_at_once_only_if_there_is_room_and_never_three(self):
        first = self.go(self.MAC); self.assertTrue(first)
        self.assertIsNone(self.go(self.MAC, room=False))
        self.assertTrue(self.go(self.MAC)); self.assertIsNone(self.go(self.MAC))
        self.leave(first); self.assertTrue(self.go(self.MAC, room=False))

    def test_one_simulator_and_the_rest_do_not_wait_for_it(self):
        self.assertTrue(self.go(self.PHONE)); self.assertIsNone(self.go(self.PHONE))
        self.assertTrue(self.go(self.MAC, before=[self.PHONE]))

    def test_first_come_first_served(self):
        self.assertIsNone(self.go(self.MAC, before=[self.MAC])); self.assertIsNone(self.go(self.MAC, before=[self.PHONE]))
        self.assertTrue(self.go(self.MAC))

    def test_what_measures_runs_alone(self):
        first = self.go(self.MAC); self.assertIsNone(self.go(self.ALONE))
        self.leave(first); self.assertTrue(self.go(self.ALONE)); self.assertIsNone(self.go(self.MAC))

    def test_a_refusal_keeps_no_lock(self):
        first, second = self.go(self.MAC), self.go(self.MAC)
        self.assertIsNone(self.go(self.PHONE)); self.leave(second)
        self.assertTrue(self.go(self.PHONE))

    def test_it_respects_the_old_script(self):
        old = subprocess.Popen(['/usr/bin/lockf', '-k', str(turno.FOLDER / turno.LANES[0]), 'sleep', '5'])
        self.addCleanup(lambda: (old.terminate(), old.wait()))
        for _ in range(100):
            probe = turno.take(turno.LANES[0])
            if not probe: break
            probe.close(); time.sleep(0.02)
        self.assertIsNone(self.go(self.MAC, room=False))

    def test_what_it_needs_is_read_in_the_script(self):
        script = turno.FOLDER / 'x.sh'; script.write_text('zsh ios/build.sh test')
        self.assertEqual(turno.needs(['zsh', str(script)]), self.PHONE); self.assertEqual(turno.needs(['zsh', 'scripts/check.sh', '--all']), self.MAC)
        self.assertEqual(turno.needs(['python3', 'scripts/bench.py']), self.ALONE)

    def test_one_that_died_waiting_holds_nobody(self):
        dead = subprocess.Popen(['true']); dead.wait()
        folder = turno.FOLDER / 'deep-work-cola'; folder.mkdir()
        (folder / 'x.json').write_text(json.dumps({'pid': dead.pid, 'since': 0, **self.MAC}))
        self.assertEqual(turno.queue(), []); self.held.append(turno.turn(['true'], 1, room=lambda: True)); self.assertEqual(len(self.held[0]), 1)


if __name__ == '__main__': unittest.main()
