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
import threading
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

    def test_what_was_left_of_the_mac_is_kept(self):
        watch = turno.Watch(1); time.sleep(2.3); left = watch.end()
        self.assertTrue(0 < left['memoria'] <= 100 and 0 <= left['procesador'][1] <= left['procesador'][0] <= 100, left)
        self.assertIsNotNone(watch.process.returncode)

    def test_what_works_beside_another_gives_way(self):
        with tempfile.TemporaryDirectory() as folder:
            env = {**os.environ, 'TURNO_LOG': folder + '/x', 'TURNO_CARPETA': folder}
            def run_nice(): return subprocess.run([sys.executable, '-c', f"""import sys; sys.path.insert(0, {str(PROJECT / 'scripts')!r}); import turno
turno.turn.__defaults__ = (lambda running=1: True, 0.05)  # Whatever this Mac has left now.
sys.exit(turno.main(['9', 'sh', '-c', 'exit $(ps -o nice= -p $$)']))"""], env=env).returncode
            usual = os.nice(0); self.assertEqual(run_nice(), min(19, usual + 10))  # 19 is the last: inside a turn it is already near.
            with open(Path(folder) / turno.LANES[0], 'a') as first:
                turno.fcntl.flock(first, turno.fcntl.LOCK_EX); self.assertEqual(run_nice(), min(19, usual + 15))
            self.assertEqual([json.loads(line)['orden'][:5] for line in Path(folder, 'x').read_text().splitlines()], ['sh -c'] * 2)

    def test_what_was_asked_for_a_turn_is_not_passed_on(self):
        with tempfile.TemporaryDirectory() as folder:
            script = [sys.executable, str(PROJECT / 'scripts/turno.py'), '5', 'sh', '-c', 'exit ${TURNO_SOLO:-0}${TURNO_IPHONE:-}']
            env = {**os.environ, 'TURNO_LOG': folder + '/x', 'TURNO_CARPETA': folder, 'TURNO_SOLO': '1', 'TURNO_IPHONE': '1'}
            self.assertEqual(subprocess.run(script, env=env).returncode, 0)

    def test_these_checks_look_like_no_simulator_from_outside(self):
        text = Path(__file__).read_text()
        self.assertEqual([line for line in text.splitlines() if 'exec -a ' in line and 'de-mentira' not in line and 'line for line' not in line], [])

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
        settle = mock.patch.object(turno, 'SETTLE', 0); settle.start(); self.addCleanup(settle.stop)
        self.held = []; self.addCleanup(lambda: [self.leave(each) for each in list(self.held)])

    def go(self, own, before=(), room=True):
        locks = turno.grant(own, list(before), lambda running: room if isinstance(room, bool) else running in room)
        if locks: self.held.append(locks)
        return locks

    def leave(self, locks):
        for file in locks: file.close()
        self.held.remove(locks)

    def test_five_at_most_and_each_only_if_there_is_room_for_it(self):
        first = self.go(self.MAC); self.assertTrue(first)
        self.assertIsNone(self.go(self.MAC, room=False))
        for running in range(1, 5):
            self.assertIsNone(self.go(self.MAC, room=[each for each in range(1, 5) if each != running])); self.assertTrue(self.go(self.MAC, room=[running]))
        self.assertIsNone(self.go(self.MAC))
        self.leave(first); self.assertTrue(self.go(self.MAC, room=False))

    def test_each_one_more_asks_for_more(self):
        for idle in (0, 400):
            passed = []
            for running in range(1, 5):
                least = next(left for left in range(101) if self.room(running, left, 100, idle)), next(left for left in range(101) if self.room(running, 100, left, idle))
                passed.append(least)
            self.assertEqual(passed, sorted(passed)); self.assertEqual([len(set(each)) for each in zip(*passed)], [4, 4])

    def room(self, running, memory, processor, idle):
        said = {'pmset': "Now drawing from 'AC Power'", 'sysctl': str(memory), 'iostat': f'0 0 {processor} 1.0 1.0 1.0', 'ioreg': f'"HIDIdleTime" = {int(idle * 1e9)}'}
        with mock.patch.object(turno, 'read', lambda name, *_, **__: said[name]): return turno.room(running)

    def test_the_third_is_judged_as_the_third_in_whatever_lane_it_goes(self):
        self.go(self.MAC); second = self.go(self.MAC); self.go(self.MAC); self.leave(second)
        self.assertIsNone(self.go(self.MAC, room=[1])); self.assertTrue(self.go(self.MAC, room=[2]))

    def test_beside_a_simulator_three_at_most(self):
        phone = self.go(self.PHONE); self.assertTrue(all(self.go(self.MAC) for _ in range(3))); self.assertIsNone(self.go(self.MAC))
        self.leave(phone); self.assertTrue(self.go(self.MAC)); self.assertTrue(self.go(self.MAC)); self.assertIsNone(self.go(self.MAC))

    def test_a_simulator_waits_with_its_lane_until_only_three_are_beside(self):
        first, second, *rest = (self.go(self.MAC) for _ in range(5)); self.assertTrue(all(rest)); self.leave(first); got = []
        phone = threading.Thread(target=lambda: got.append(turno.grant(self.PHONE, [], lambda running: True, every=0.02)), daemon=True); phone.start()
        # Seen in what it writes: trying the lock could take it from the phone at that very moment.
        for _ in range(500):
            if (turno.FOLDER / turno.LANES[0]).read_text() == 'simulador': break
            time.sleep(0.01)
        time.sleep(0.1); self.assertEqual(got, []); self.assertIsNone(self.go(self.MAC))
        self.leave(second); phone.join(20); self.assertTrue(got and got[0]); self.held.append(got[0])
        self.assertIsNone(self.go(self.MAC)); self.leave(rest[0]); self.assertTrue(self.go(self.MAC))

    def test_the_third_waits_until_the_last_one_has_taken_its_memory(self):
        with mock.patch.object(turno, 'SETTLE', 20):
            first, second = self.go(self.MAC), self.go(self.MAC); self.assertTrue(first and second); self.assertIsNone(self.go(self.MAC))
            for each in (first, second): os.utime(each[0].name, (time.time() - 21,) * 2)
            self.assertTrue(self.go(self.MAC))

    def test_a_simulator_only_in_the_first_lane_so_never_two(self):
        first = self.go(self.MAC); self.assertIsNone(self.go(self.PHONE))
        self.leave(first); self.assertTrue(self.go(self.PHONE)); self.assertIsNone(self.go(self.PHONE)); self.assertTrue(self.go(self.MAC))

    def test_first_come_first_served(self):
        self.assertIsNone(self.go(self.MAC, before=[self.MAC])); self.assertIsNone(self.go(self.PHONE, before=[self.MAC]))
        # The one that waits for the simulator's lane is not overtaken in it; in the other, that it cannot use, it loses nothing.
        second = self.go(self.MAC, before=[self.PHONE]); self.assertTrue(second[0].name.endswith(turno.LANES[1]))
        self.assertTrue(self.go(self.PHONE))

    def test_what_measures_runs_alone_and_nobody_slips_in_before_it(self):
        first = self.go(self.MAC); self.assertIsNone(self.go(self.ALONE)); self.assertIsNone(self.go(self.MAC, before=[self.ALONE]))
        self.assertIsNone(self.go(self.MAC, before=[{'phone': True, 'alone': True}]))
        # Behind another that waits it is not the next yet, and meanwhile the lanes are used.
        other = self.go(self.MAC, before=[self.PHONE, self.ALONE]); self.assertTrue(other); self.leave(other)
        self.assertIsNone(self.go(self.MAC, before=[self.PHONE, self.ALONE, self.MAC]))
        self.leave(first); self.assertTrue(self.go(self.ALONE)); self.assertIsNone(self.go(self.MAC))

    def test_what_measures_lets_the_others_by_until_it_has_waited_enough(self):
        first, new, old = self.go(self.MAC), {**self.ALONE, 'since': time.time() - 5}, {**self.ALONE, 'since': time.time() - turno.PATIENCE - 5}
        self.assertIsNone(self.go(self.ALONE)); self.assertIsNone(self.go(self.MAC, before=[old])); second = self.go(self.MAC, before=[new]); self.assertTrue(second)
        self.leave(first); self.assertIsNone(self.go(self.PHONE, before=[old])); self.assertIsNone(self.go(self.ALONE))
        phone = self.go(self.PHONE, before=[new]); self.assertTrue(phone)
        # Among those that measure, the order they came in; and with the Mac empty it does not wait any more.
        self.leave(phone); self.leave(second); self.assertIsNone(self.go(self.ALONE, before=[new])); self.assertTrue(self.go(self.ALONE))

    def test_a_refusal_keeps_no_lock(self):
        second = self.go(self.MAC, before=[self.PHONE]); self.assertIsNone(self.go(self.ALONE))
        self.assertTrue(self.go(self.PHONE)); self.leave(second); self.assertTrue(self.go(self.MAC))

    def test_it_respects_the_old_script(self):
        old = subprocess.Popen(['/usr/bin/lockf', '-k', str(turno.FOLDER / turno.LANES[0]), 'sleep', '5'])
        self.addCleanup(lambda: (old.terminate(), old.wait()))
        for _ in range(100):
            probe = turno.take(turno.FOLDER / turno.LANES[0])
            if not probe: break
            probe.close(); time.sleep(0.02)
        self.assertIsNone(self.go(self.MAC, room=False)); self.assertIsNone(self.go(self.PHONE)); self.assertTrue(self.go(self.MAC))

    def test_what_it_needs_is_read_in_the_scripts_it_calls_too(self):
        inner, outer = turno.FOLDER / 'inner.sh', turno.FOLDER / 'outer.zsh'
        inner.write_text('zsh ios/build.sh test'); outer.write_text(f'cd x\nzsh "{inner}"')
        self.assertEqual(turno.needs(['zsh', str(outer)]), self.PHONE); self.assertEqual(turno.needs(['python3', 'scripts/bench.py']), self.ALONE)
        self.assertEqual(turno.needs(['zsh', str(PROJECT / 'scripts/check.sh'), '--all']), self.MAC)
        outer.write_text(f'U={turno.FOLDER}\nzsh $U/inner.sh'); self.assertEqual(turno.needs(['zsh', str(outer)]), self.PHONE)
        outer.write_text(f'python3 {PROJECT}/scripts/verify.py unit'); self.assertEqual(turno.needs(['zsh', str(outer)]), self.MAC)
        with mock.patch.dict(os.environ, {'TURNO_IPHONE': '1'}): self.assertEqual(turno.needs(['true']), self.PHONE)

    def test_only_a_destination_that_is_a_simulator_waits_for_it(self):
        script = turno.FOLDER / 'script.sh'
        for order, needs in ((f'zsh {PROJECT}/ios/device.sh install', self.MAC), (f'zsh {PROJECT}/ios/build.sh', self.MAC), (f'zsh {PROJECT}/ios/build.sh build-for-testing', self.MAC),
                             ("xcodebuild -scheme DeepWork \\\n  -destination 'generic/platform=iOS' build", self.MAC), ("xcodebuild -scheme X -destination 'platform=macOS' test", self.MAC),
                             (f"DESTINO='platform=iOS Simulator,id=A' zsh {PROJECT}/ios/build.sh", self.PHONE), (f'DESTINO="id=$D" zsh {PROJECT}/ios/build.sh', self.PHONE),
                             (f'zsh {PROJECT}/ios/build.sh test-without-building', self.PHONE), ('xcodebuild -scheme DeepWork test', self.PHONE),
                             (f'zsh {PROJECT}/ios/device.sh\nzsh {PROJECT}/ios/recorridos.sh', self.PHONE)):
            script.write_text(order)
            with self.subTest(order): self.assertEqual(turno.needs(['zsh', str(script)]), needs)
        script.write_text(f'zsh {PROJECT}/ios/build.sh')
        with mock.patch.dict(os.environ, {'DESTINO': 'id=A'}): self.assertEqual(turno.needs(['zsh', str(script)]), self.PHONE)

    def test_a_ticket_left_behind_holds_nobody_even_if_its_number_is_someone_else_now(self):
        folder = turno.FOLDER / 'deep-work-cola'; folder.mkdir()
        (folder / f'{os.getpid()}-1.json').write_text(json.dumps({'since': 0, **self.MAC}))
        own, locks = turno.turn(['true'], 1, room=lambda lane: True); self.held.append(locks)
        self.assertEqual((own, len(locks), list(folder.iterdir())), (self.MAC, 1, []))

    def test_a_ticket_is_never_seen_without_its_lock(self):
        seen, rename = [], Path.rename
        def renamed(path, target):
            seen.append(turno.queue()); rename(path, target); seen.append(turno.take(target))
        with mock.patch.object(Path, 'rename', renamed): self.held.append(turno.turn(['true'], 1, room=lambda lane: True)[1])
        self.assertEqual(seen, [[], None])

    def test_a_queue_that_is_not_the_real_one_never_turns_the_simulator_off(self):
        with mock.patch.object(turno, 'read', return_value='1') as said, mock.patch.object(turno.subprocess, 'Popen') as later: turno.quiet_phone()
        said.assert_not_called(); later.assert_not_called()

    def test_the_simulator_stays_on_for_a_while_and_goes_off_now_only_without_memory(self):
        for left, waiting, now, after in (('60', [], False, True), ('20', [], True, False), ('20', [self.PHONE], False, False), ('60', [self.PHONE], False, False), ('60', [self.MAC], False, True)):
            with self.subTest(left=left, waiting=waiting), mock.patch.object(turno, 'read', return_value=left) as said, mock.patch.object(turno, 'FOLDER', Path(tempfile.gettempdir())), \
                    mock.patch.object(turno, 'queue', return_value=waiting), mock.patch.object(turno.subprocess, 'Popen') as later: turno.quiet_phone()
            self.assertEqual((any('shutdown' in call.args for call in said.call_args_list), later.called), (now, after))
            if after: self.assertEqual(later.call_args.args[0][2:], ['--apagar', str(turno.WARM)])

    def test_nobody_comes_in_while_a_simulator_starts(self):
        for listing, young in (('  00:12 launchd_sim', True), ('01:29 launchd_sim', True), ('01:30 launchd_sim', False), ('01:00:05 launchd_sim', False), ('01-00:00:05 launchd_sim', False),
                               ('00:05 launchd', False), ('10:00 launchd_sim\n00:03 launchd_sim', True), ('', False)):
            with self.subTest(listing): self.assertEqual(turno.newborn(listing), young)
        self.assertFalse(turno.newborn())  # Not the real queue.
        with mock.patch.object(turno, 'newborn', side_effect=[True, True, False]) as asked, mock.patch.object(turno, 'grant', wraps=turno.grant) as granted:
            self.held.append(turno.turn(['true'], 1, room=lambda lane: True, every=0.01)[1])
        self.assertEqual((asked.call_count, granted.call_count), (3, 1))

    def test_it_goes_off_unless_another_turn_of_it_came_or_waits(self):
        first = turno.FOLDER / turno.LANES[0]
        def off(waiting=(), text='', later=False):
            first.write_text(text); os.utime(first, (time.time() + (60 if later else -60),) * 2)
            with mock.patch.object(turno, 'read') as said, mock.patch.object(turno, 'queue', return_value=list(waiting)): turno.cool(0)
            return said.called
        self.assertTrue(off()); self.assertTrue(off(text='simulador')); self.assertTrue(off(later=True)); self.assertTrue(off(waiting=[self.MAC]))
        self.assertFalse(off(waiting=[self.PHONE])); self.assertFalse(off(text='simulador', later=True))

    def test_asking_where_the_sdk_is_is_no_simulator(self):
        for said, kind in (('xcodebuild -sdk macosx -version Path', 'otro'), ('xcodebuild -sdk macosx -find swiftc', 'compilar'), ('xcodebuild -project ios/DeepWork.xcodeproj -scheme DeepWork test', 'simulador'),
                           ('xcodebuild test-without-building -xctestrun x.xctestrun', 'simulador'),
                           # The one for the phone, and the one that only compiles for the simulator: whoever watches the other lanes lets them be.
                           ('xcodebuild -scheme DeepWork -destination generic/platform=iOS build', 'compilar'),
                           ('xcodebuild -scheme DeepWork -destination generic/platform=iOS Simulator build', 'compilar'),
                           ('xcodebuild -scheme DeepWork -destination platform=iOS Simulator,id=A build', 'simulador')):
            self.assertEqual(turno.kind([said + ' ']), kind)

    def test_one_that_starts_a_simulator_in_the_second_lane_is_stopped(self):
        # Not called `simctl`: whoever watches the turn these checks run in would take it for a real one and stop them all.
        with mock.patch.object(turno, 'KINDS', [('simulador', ('de-mentira',))]), contextlib.redirect_stderr(io.StringIO()) as said:
            self.assertEqual(run(['sh', '-c', 'exec -a de-mentira sleep 20'], 30, grace=0.2, spent=collections.Counter(), every=0.1, forbidden='simulador'), 124)
        self.assertIn('TURNO_IPHONE=1', said.getvalue())


if __name__ == '__main__': unittest.main()
