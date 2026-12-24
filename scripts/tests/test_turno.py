"""The turn is given back: a command that hangs is stopped with everything it started."""
import collections
import contextlib
import io
import json
import os
from pathlib import Path
import plistlib
import signal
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
        # It ends once it has been counted: with the Mac full, one that lasted half a second had ended before the first look.
        folder = tempfile.TemporaryDirectory(); self.addCleanup(folder.cleanup); counted = Path(folder.name) / 'contado'
        class Spent(collections.Counter):
            def __setitem__(self, kind, seconds):
                super().__setitem__(kind, seconds)
                if kind == 'pruebas': counted.touch()
        spent = Spent()
        self.assertEqual(run(['sh', '-c', f'sh -c "until [ -e {counted} ]; do sleep 0.05; done; : /checks/uno"'], 60, spent=spent, every=0.1), 0)
        self.assertGreater(spent['pruebas'], 0)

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
            usual = os.nice(0); env['TURNO_SOLO'] = '1'; self.assertEqual(run_nice(), min(19, usual + 10)); del env['TURNO_SOLO']  # 19 is the last: inside a turn it is already near.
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

    def go(self, own, before=(), room=True, second=lambda: False):
        locks = turno.grant(own, list(before), lambda running: room if isinstance(room, bool) else running in room, second=second)
        if locks: self.held.append(locks)
        return locks

    def leave(self, locks):
        for file in locks: file.close()
        self.held.remove(locks)

    def test_four_of_the_mac_at_most_and_each_only_if_there_is_room_for_it(self):
        held = [self.go(self.MAC, room=False)]; self.assertTrue(held[0])  # With the Mac empty it always goes in.
        self.assertIsNone(self.go(self.MAC, room=False))
        for running in range(1, 4):
            self.assertIsNone(self.go(self.MAC, room=[each for each in range(1, 5) if each != running])); held.append(self.go(self.MAC, room=[running])); self.assertTrue(held[-1])
        self.assertIsNone(self.go(self.MAC))
        for each in held: self.leave(each)
        self.assertTrue(self.go(self.MAC, room=False))

    def test_one_of_the_mac_never_takes_the_lane_of_the_simulator(self):
        macs = [self.go(self.MAC) for _ in range(3)]; self.assertNotIn(turno.LANES[0], [Path(each[0].name).name for each in macs])
        # Neither those that run nor those that came before and wait hold it back.
        phone = self.go(self.PHONE, before=[self.MAC, self.MAC]); self.assertEqual(Path(phone[0].name).name, turno.LANES[0])

    def test_beside_the_simulator_one_of_the_mac_that_has_waited_enough_goes_in_without_room(self):
        self.go(self.PHONE); new, old = {**self.MAC, 'since': time.time() - 5}, {**self.MAC, 'since': time.time() - turno.OVERTAKEN - 5}
        self.assertIsNone(self.go(new, room=False)); self.assertTrue(self.go(old, room=False)); self.assertIsNone(self.go(old, room=False))  # Only one.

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
        self.leave(phone); self.assertTrue(self.go(self.MAC)); self.assertIsNone(self.go(self.MAC))

    def test_a_simulator_waits_with_its_lane_until_only_three_are_beside(self):
        second, *rest = (self.go(self.MAC) for _ in range(4)); self.assertTrue(second and all(rest)); got = []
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

    def test_without_the_second_a_simulator_only_in_the_first_lane_so_never_two(self):
        self.assertTrue(self.go(self.MAC)); self.assertTrue(self.go(self.PHONE)); self.assertIsNone(self.go(self.PHONE)); self.assertTrue(self.go(self.MAC))

    def test_the_second_simulator_is_for_who_takes_the_given_one_and_while_nobody_is_at_the_mac(self):
        EITHER, away = {**self.PHONE, 'either': True}, {'second': lambda: True}
        first = self.go(self.PHONE); self.assertIsNone(self.go(self.PHONE, **away)); self.assertIsNone(self.go(EITHER, second=lambda: False))
        other = self.go(EITHER, before=[self.PHONE, self.MAC], **away); self.assertTrue(other[1].name.endswith(turno.SECOND_LOCK))
        self.assertIsNone(self.go(EITHER, **away))  # Never three.
        # Both count: two more beside them, not three.
        self.assertTrue(self.go(self.MAC) and self.go(self.MAC)); self.assertIsNone(self.go(self.MAC))
        self.leave(other); self.assertIsNone(self.go(EITHER, before=[EITHER], **away)); self.assertTrue(self.go(EITHER, **away))
        self.leave(first)

    def test_who_waits_for_the_second_is_not_left_without_a_lane_by_those_behind(self):
        EITHER = {**self.PHONE, 'either': True}; self.go(self.PHONE)
        self.assertIsNone(self.go(self.MAC, before=[EITHER], second=lambda: True))
        self.assertTrue(self.go(self.MAC, before=[EITHER], second=lambda: False))  # It cannot go in: nobody waits for it.

    def test_who_can_use_either_leaves_the_first_to_who_can_only_use_that(self):
        EITHER = {**self.PHONE, 'either': True}
        def go(narrow, may=True):
            locks = turno.grant(EITHER, [], lambda running: True, second=lambda: may, narrow=narrow); names = [Path(each.name).name for each in locks]
            for each in locks: each.close()
            return names
        self.assertEqual([go(False), go(True), go(True, may=False)], [[turno.LANES[0]], [turno.LANES[1], turno.SECOND_LOCK], [turno.LANES[0]]])
        beside = [turno.take(turno.FOLDER / name) for name in turno.LANES[1:4]]; self.addCleanup(lambda: [each.close() for each in beside])
        self.assertEqual(go(True), [turno.LANES[0]])  # Without a lane for the second it does not wait for one with the first empty.

    def test_two_simulators_never_start_at_once(self):
        EITHER, away = {**self.PHONE, 'either': True}, {'second': lambda: True}
        with mock.patch.object(turno, 'SETTLE', 20):
            first = self.go(self.PHONE); self.assertIsNone(self.go(EITHER, **away)); os.utime(first[0].name, (time.time() - 21,) * 2)
            self.assertTrue(self.go(EITHER, **away)); self.leave(first); self.assertIsNone(self.go(self.PHONE))
            os.utime(turno.FOLDER / turno.SECOND_LOCK, (time.time() - 21,) * 2); self.assertTrue(self.go(self.PHONE))

    def test_the_second_needs_the_plug_and_memory_more_with_someone_at_the_mac(self):
        def may(battery='AC', memory=60, idle=600, there=True, on=False):
            said = {'pmset': f"Now drawing from '{battery} Power'", 'sysctl': str(memory), 'ioreg': f'"HIDIdleTime" = {int(idle * 1e9)}'}
            with mock.patch.multiple(turno, real=lambda: True, there=lambda: there, simulated=lambda _: [1] if on else [], read=lambda name, *_, **__: said[name]): return turno.second()
        self.assertEqual([may(), may(battery='Battery'), may(memory=39), may(there=False)], [True, False, False, False])
        # To start it with someone at the Mac, more; already on, less: what it takes is not there any more.
        self.assertEqual([may(idle=30, memory=45), may(idle=30, memory=44), may(idle=30, memory=35, on=True), may(memory=34, on=True), may(battery='Battery', on=True)], [True, False, True, False, False])
        self.assertFalse(turno.second())  # Not the real queue.

    def test_a_simulator_written_in_any_of_its_scripts_is_the_only_one_it_can_use(self):
        inner, outer = Path(turno.FOLDER) / 'inner.sh', Path(turno.FOLDER) / 'outer.sh'
        outer.write_text(f'zsh {PROJECT}/ios/recorridos.sh --con-turno\nzsh {inner}')
        for text, either in (('true', True), ('xcrun simctl io booted screenshot x', False), ('xcrun simctl shutdown "Turno 17e"', False),
                             ('xcodebuild -destination id=FCDCF006-D5EA-490D-B691-F56EED08ADDF test', False), ('n=${TURNO_SIMULADOR:-Turno 17e}', True)):
            inner.write_text(text)
            with self.subTest(text): self.assertEqual(turno.needs(['zsh', str(outer)]).get('either', False), either)

    def test_first_come_first_served(self):
        self.assertIsNone(self.go(self.MAC, before=[self.MAC])); self.assertIsNone(self.go(self.PHONE, before=[self.PHONE]))
        # The one that waits for the simulator's lane is not overtaken in it; in the other, that it cannot use, it loses nothing.
        second = self.go(self.MAC, before=[self.PHONE]); self.assertTrue(second[0].name.endswith(turno.LANES[1]))
        self.assertTrue(self.go(self.PHONE))

    def test_of_two_for_the_simulator_the_short_goes_first_until_the_long_has_waited_enough(self):
        long, mac, short = {'name': 'long', 'since': 100, **self.PHONE}, {'name': 'mac', 'since': 200, **self.MAC}, {'name': 'short', 'since': 300, **self.PHONE, 'short': True}
        everyone = [long, mac, short]
        def order(now):
            def before(own): return [each['name'] for each in turno.ahead(own, [each for each in everyone if each is not own], now)]
            found = sorted(everyone, key=lambda own: len(before(own)))
            # One order for all: each has before it exactly those that say they go first, so nobody waits in a circle.
            for place, own in enumerate(found): self.assertEqual(before(own), [each['name'] for each in found[:place]])
            return [each['name'] for each in found]
        self.assertEqual(order(400), ['short', 'mac', 'long'])  # The one of the Mac keeps its place.
        self.assertEqual(order(100 + turno.OVERTAKEN), ['long', 'mac', 'short'])

    def test_some_flows_by_name_are_short_and_a_whole_run_is_not(self):
        script = Path(turno.FOLDER) / 'uno.sh'
        script.write_text('xcodebuild -scheme DeepWork -destination "platform=iOS Simulator,id=A" -only-testing:DeepWorkUITests/FlowTests/testSearch test')
        self.assertEqual(turno.needs(['zsh', str(script)]), {**self.PHONE, 'short': True})
        self.assertEqual(turno.needs(['zsh', str(PROJECT / 'ios/recorridos.sh'), '--con-turno']), {**self.PHONE, 'either': True})
        with mock.patch.dict(os.environ, {'TURNO_CORTO': '1'}):
            self.assertEqual(turno.needs(['zsh', str(PROJECT / 'ios/recorridos.sh'), '--con-turno']), {**self.PHONE, 'short': True, 'either': True})
            self.assertEqual(turno.needs(['true']), self.MAC)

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
                             (f'zsh {PROJECT}/ios/device.sh\nzsh {PROJECT}/ios/recorridos.sh', {**self.PHONE, 'either': True})):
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
            if after: self.assertEqual(later.call_args.args[0][2:], ['--apagar', str(turno.WARM), turno.SIMULATOR])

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
            with mock.patch.object(turno, 'read') as said, mock.patch.object(turno, 'queue', return_value=list(waiting)), mock.patch.object(turno, 'carried', return_value=False): turno.cool(0)
            return said.called
        self.assertTrue(off()); self.assertTrue(off(text='simulador')); self.assertTrue(off(later=True)); self.assertTrue(off(waiting=[self.MAC]))
        self.assertFalse(off(waiting=[self.PHONE])); self.assertFalse(off(text='simulador', later=True))

    def test_the_second_goes_off_even_if_others_wait_because_they_may_never_get_it(self):
        lock = turno.FOLDER / turno.SECOND_LOCK
        for ago, off in ((60, True), (-60, False)):
            lock.write_text(''); os.utime(lock, (time.time() - ago,) * 2)
            with mock.patch.object(turno, 'read') as said, mock.patch.object(turno, 'queue', return_value=[self.PHONE]), mock.patch.object(turno, 'carried', return_value=False): turno.cool(0, turno.SECOND)
            self.assertEqual([call.args[-1] for call in said.call_args_list], [turno.SECOND] if off else [])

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


class TestPower(unittest.TestCase):
    MAC, PHONE = TestLanes.MAC, TestLanes.PHONE

    def test_who_comes_in_with_each_power(self):
        for now, own, busy, comes in (((False, 10, True), self.PHONE, True, True), ((True, 90, True), self.MAC, False, False), ((True, 39, False), self.MAC, False, False),
                                      ((True, 40, False), self.MAC, False, True), ((True, 40, False), self.MAC, True, False), ((True, 90, False), self.PHONE, False, False), (None, self.MAC, False, False)):
            with self.subTest(now=now, own=own, busy=busy): self.assertEqual(turno.unpowered(own, now, busy) is None, comes)

    def test_the_power_is_read_from_what_macos_says(self):
        battery, plugged = "Now drawing from 'Battery Power'\n -InternalBattery-0 (id=1)\t25%; discharging;", "Now drawing from 'AC Power'\n -InternalBattery-0 (id=1)\t100%; charged;"
        for said, lid, now in ((battery, '"AppleClamshellState" = Yes', (True, 25, True)), (battery, '"AppleClamshellState" = No\n"AppleClamshellCausesSleep" = Yes', (True, 25, False)),
                               (plugged, '"AppleClamshellState" = Yes', (False, 100, True)), ("Now drawing from 'AC Power'", '', (False, 100, False)), ('', '', None)):
            with self.subTest(now), mock.patch.object(turno, 'read', lambda name, *_: said if name == 'pmset' else lid):
                self.assertEqual(turno.power(), now); self.assertEqual(turno.carried(), bool(now and now[0] and now[2]))
        with mock.patch.object(turno, 'read', side_effect=subprocess.TimeoutExpired('pmset', 5)): self.assertIsNone(turno.power()); self.assertFalse(turno.carried())

    def test_in_the_real_queue_it_waits_for_the_plug_and_on_battery_the_phone_holds_nobody(self):
        with tempfile.TemporaryDirectory() as folder, contextlib.redirect_stderr(io.StringIO()) as said, mock.patch.object(turno, 'FOLDER', Path(folder)), mock.patch.object(turno, 'LOOK', 0.01), \
                mock.patch.object(turno, 'real', return_value=True), mock.patch.object(turno, 'newborn', return_value=False), mock.patch.object(turno, 'queue', return_value=[{'since': 0, **self.PHONE}]), \
                mock.patch.object(turno, 'power', side_effect=[(True, 80, True), (True, 80, True), (True, 30, False), (True, 80, False)]) as asked:
            held = turno.turn(['true'], 1, room=lambda running: False, every=0.01)[1]
            self.assertTrue(held[0].name.endswith(turno.LANES[1])); self.assertEqual(asked.call_count, 4); [file.close() for file in held]
        self.assertEqual(said.getvalue().count('cerrado y con batería'), 1)

    def test_on_battery_there_is_no_room_beside_another(self):
        with mock.patch.object(turno, 'read', return_value="Now drawing from 'Battery Power' 99%"): self.assertFalse(turno.room(1))

    def state(self, pid): return subprocess.run(['ps', '-o', 'stat=', '-p', str(pid)], capture_output=True, text=True).stdout.strip()[:1]

    def bystander(self):
        other = subprocess.Popen(['sleep', '60']); self.addCleanup(lambda: (other.kill(), other.wait())); return other.pid

    def test_closed_on_battery_all_of_it_stays_still_and_that_time_does_not_count(self):
        with tempfile.TemporaryDirectory() as folder, contextlib.redirect_stderr(io.StringIO()) as said:
            pids, go, seen, spent, other = Path(folder) / 'pids', Path(folder) / 'go', [], collections.Counter(), self.bystander()
            def halt():
                # Until both are born, it is open; and they do not end until they have been seen still: with the Mac loaded they were gone before.
                if not pids.exists() or len(pids.read_text().split()) < 2: return False
                seen.append([self.state(pid) for pid in (*pids.read_text().split(), other)])
                if len(seen) == 12: go.touch()
                return len(seen) < 12
            # The grandchild has a group of its own: stopping the one of the turn would leave it going.
            script = f'import os,subprocess; c=subprocess.Popen(["sh","-c","while [ ! -e {go} ]; do sleep 0.05; done"],start_new_session=True); open({str(pids)!r},"w").write(f"{{os.getpid()}} {{c.pid}}"); raise SystemExit(c.wait()+7)'
            self.assertEqual(run([sys.executable, '-c', script], 4, spent=spent, every=0.05, halt=halt, others=lambda: [other], look=0.4), 7)
            self.assertEqual(seen[1:12], [['T', 'T', 'T']] * 11); self.assertGreater(spent['parado'], 4); self.assertNotEqual(self.state(other), 'T')
        self.assertEqual(said.getvalue().count('se queda parado'), 1)

    def test_one_that_ended_before_being_frozen_just_ends(self):
        asked, other = [], self.bystander()
        def halt(): asked.append(1); time.sleep(0.3 if len(asked) == 1 else 0); return len(asked) < 50
        with contextlib.redirect_stderr(io.StringIO()): self.assertEqual(run(['sh', '-c', 'exit 7'], 5, spent=collections.Counter(), every=0.05, halt=halt, others=lambda: [other], look=0), 7)
        self.assertLessEqual(len(asked), 2); self.assertNotEqual(self.state(other), 'T')

    def test_what_is_born_later_is_frozen_too_and_a_look_that_fails_leaves_nothing_frozen(self):
        first, late, looks, seen = self.bystander(), self.bystander(), [], []
        # It ends when it has been looked at enough: with the Mac full, one that lasted 0.3 s had ended before the first look.
        folder = tempfile.TemporaryDirectory(); self.addCleanup(folder.cleanup); enough = Path(folder.name) / 'ya'
        def others():
            looks.append(1)
            if len(looks) == 2: raise subprocess.CalledProcessError(1, 'ps')  # With the first already stopped.
            return [first] if len(looks) < 5 else [first, late]
        def halt():
            seen.append((self.state(first), self.state(late)))
            if len(seen) == 6: enough.touch()
            return len(seen) < 6
        with contextlib.redirect_stderr(io.StringIO()): self.assertEqual(run(['sh', '-c', f'until [ -e {enough} ]; do sleep 0.05; done'], 60, every=0.05, halt=halt, others=others, look=0.05), 0)
        self.assertEqual((seen[1][0], seen[1][1] == 'T', seen[5]), ('T', False, ('T', 'T'))); self.assertNotIn('T', (self.state(first), self.state(late)))

    def test_one_that_is_ended_while_frozen_ends_and_leaves_nothing_frozen(self):
        with tempfile.TemporaryDirectory() as folder:
            pid = Path(folder) / 'pid'
            turn = subprocess.Popen([sys.executable, '-c', f"""import sys; sys.path.insert(0, {str(PROJECT / 'scripts')!r}); import turno; from pathlib import Path
whole = turno.run
turno.run = lambda *a, **k: whole(*a, **{{**k, 'halt': lambda: Path({str(pid)!r}).exists(), 'look': 0.1, 'every': 0.05}})
sys.exit(turno.main(['60', 'sh', '-c', 'echo $$ > {pid}; sleep 60']))"""], env={**os.environ, 'TURNO_LOG': folder + '/x', 'TURNO_CARPETA': folder}, stderr=subprocess.DEVNULL)
            self.addCleanup(lambda: (turn.kill(), turn.wait()))
            for _ in range(200):
                if pid.exists() and pid.read_text().strip() and self.state(pid.read_text().strip()) == 'T': break
                time.sleep(0.05)
            self.assertEqual(self.state(pid.read_text().strip()), 'T'); turn.send_signal(signal.SIGTERM)
            self.assertEqual(turn.wait(15), 128 + signal.SIGTERM); self.assertIn(self.state(pid.read_text().strip()), ('', 'Z'))

    def test_the_simulator_of_the_queue_and_no_other_is_frozen_with_it(self):
        with tempfile.TemporaryDirectory() as folder:
            ours, theirs = 'A' * 8 + '-1111-1111-1111-' + 'A' * 12, 'B' * 8 + '-1111-1111-1111-' + 'B' * 12
            for udid, name in ((ours, turno.SIMULATOR), (theirs, 'iPhone 18 Pro')): (Path(folder) / udid).mkdir(); (Path(folder) / udid / 'device.plist').write_bytes(plistlib.dumps({'name': name}))
            listing = f'  11 launchd_sim /x/Devices/{theirs}/data/a.plist\n  12 launchd_sim /x/Devices/{ours}/data/a.plist\n  13 grep launchd_sim /x/Devices/{ours}/\n'
            with mock.patch.object(turno.subprocess, 'check_output', return_value=listing), mock.patch.object(turno, 'family', side_effect=lambda root: [root, 99]): self.assertEqual(turno.simulated(devices=Path(folder)), [12, 99])
            with mock.patch.object(turno.subprocess, 'check_output', return_value='1 launchd\n'): self.assertEqual(turno.simulated(devices=Path(folder)), [])

    def test_closed_on_battery_the_simulator_goes_off_at_once_even_if_another_waits(self):
        with tempfile.TemporaryDirectory() as folder, mock.patch.object(turno, 'FOLDER', Path(folder)), mock.patch.object(turno, 'LOOK', 0.01), mock.patch.object(turno, 'queue', return_value=[self.PHONE]):
            first = Path(folder) / turno.LANES[0]; first.write_text(''); os.utime(first, (1, 1))
            with mock.patch.object(turno, 'read') as said, mock.patch.object(turno, 'carried', side_effect=[False, False, True]): turno.cool(600)
            self.assertIn('shutdown', said.call_args.args)
            with mock.patch.object(turno, 'read') as said, mock.patch.object(turno, 'carried', return_value=False): turno.cool(0.03)
            said.assert_not_called()


if __name__ == '__main__': unittest.main()
