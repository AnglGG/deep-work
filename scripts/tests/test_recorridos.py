"""The iPhone's flows are not repeated over the same content, and only over the same."""
import contextlib
import io
import json
from pathlib import Path
import subprocess
import sys
import tempfile
from types import SimpleNamespace
import unittest

PROJECT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(PROJECT / 'scripts'))
from recorridos import APP, clean, flows, once, outcome, second, sources


class TestFlows(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory(); self.addCleanup(folder.cleanup)
        self.root, self.passed, self.runs = Path(folder.name) / 'repo', Path(folder.name) / 'pasados', 0
        for name in ('ios/App/Day.swift', 'ios/README.md', 'native-swift/Day/Domain/Rules.swift', 'native-swift/Day/Domain/tests/main.swift', 'native-swift/Planner/UI/Grid.swift'):
            self.write(name, 'uno')
        (self.root / 'ios/Core/Sources').mkdir(parents=True)
        (self.root / 'ios/Core/Sources/DayDomain').symlink_to('../../../native-swift/Day/Domain')
        subprocess.run(['git', 'init', '-q'], cwd=self.root, check=True)

    def write(self, name, text):
        path = self.root / name; path.parent.mkdir(parents=True, exist_ok=True); path.write_text(text)

    def go(self, result=11, tools='27', during=lambda: None, **how):
        def work(): self.runs += 1; during(); return result
        with contextlib.redirect_stdout(io.StringIO()): passed = once(self.root, tools, work, self.passed, **how)
        return passed, self.runs

    def test_the_same_content_passes_once_and_again_only_if_asked(self):
        self.assertEqual([self.go(), self.go(), self.go(again=True)], [(True, 1), (True, 1), (True, 2)])

    def test_the_app_its_shared_rules_and_the_tools_count(self):
        self.go()
        self.write('ios/App/Day.swift', 'dos'); self.assertEqual(self.go(), (True, 2))
        self.write('native-swift/Day/Domain/Rules.swift', 'dos'); self.assertEqual(self.go(), (True, 3))
        self.write('ios/App/New.swift', 'sin confirmar'); self.assertEqual(self.go(), (True, 4))
        self.assertEqual(self.go(tools='28'), (True, 5))

    def test_what_the_iphone_does_not_use_does_not(self):
        self.go()
        for name in ('ios/README.md', 'native-swift/Day/Domain/tests/main.swift', 'native-swift/Planner/UI/Grid.swift'): self.write(name, 'dos')
        self.assertEqual(self.go(), (True, 1))

    def test_a_failure_is_never_remembered(self):
        self.assertEqual([self.go(result=0), self.go()], [(False, 1), (True, 2)])

    def test_content_that_changes_meanwhile_is_not_remembered(self):
        self.go(during=lambda: self.write('ios/App/Day.swift', 'dos'))
        self.assertEqual(self.go(), (True, 2))

    def test_every_link_of_the_real_project_brings_its_files(self):
        names = [name for name, _ in sources(PROJECT)]
        for module in ('DayDomain', 'TasksDomain', 'CaptureDomain', 'RoutinesDomain', 'SyncDomain', 'SyncAdapter'):
            self.assertTrue(any(name.startswith(f'ios/Core/Sources/{module}/') and name.endswith('.swift') for name in names), module)
        self.assertFalse(any('/tests/' in name for name in names))

    def test_they_begin_with_the_app_as_never_installed_and_the_simulator_on(self):
        def go(broken=None):
            steps = []
            def run(command, **_): steps.append(command[2:]); return SimpleNamespace(returncode=int(command[2] == broken), stderr='no')
            with contextlib.redirect_stdout(io.StringIO()) as said: return clean('U', run), steps, said.getvalue()
        self.assertEqual(go(), (True, [['bootstatus', 'U', '-b'], ['uninstall', 'U', APP], ['privacy', 'U', 'reset', 'all', APP]], ''))
        # Without that it would be another «16 de 17» that nobody understands.
        self.assertEqual(go('privacy')[::2], (False, 'Recorridos: no se pudo empezar limpio (simctl privacy): no\n'))


class TestSecond(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory(); self.addCleanup(folder.cleanup)
        self.part, self.log, self.noted = Path(folder.name) / 'pasados/clave.parte', Path(folder.name) / 'registro/r.jsonl', []

    def go(self, *runs, part=True):
        """`runs`: what comes out each time, {flow: passed}, or None without a report. Returns what `flows` says, what each run was asked for and what it printed."""
        asked, runs = [], list(runs)
        def attempt(_, result, step, chosen):
            asked.append((step, [each.split('/', 1)[1] for each in chosen if 'only' in each or 'F/' in each])); found = runs.pop(0)
            return found and (found, {flow: 'no estaba' for flow, good in found.items() if not good}, 1)
        with contextlib.redirect_stdout(io.StringIO()) as said: count = flows('U', self.part if part else None, attempt, lambda flow, why: self.noted.append((flow, why)))
        self.assertFalse(runs); return count, asked, said.getvalue()

    def test_what_fails_is_passed_once_more_and_never_hidden(self):
        count, asked, said = self.go({'F/a': True, 'F/b': False}, {'F/b': True})
        self.assertEqual((count, asked, self.noted), (2, [('test', []), ('test-without-building', ['F/b'])], [('F/b', 'no estaba')]))
        self.assertIn('✗ F/b: no estaba', said); self.assertFalse(self.part.exists())

    def test_what_fails_twice_fails_and_the_next_run_passes_only_what_was_left(self):
        self.assertEqual(self.go({'F/a': True, 'F/b': False, 'F/c': True}, {'F/b': False})[0], 0); self.assertEqual(self.noted, [])
        self.assertEqual(self.go({'F/b': True})[:2], (3, [('test', ['F/a', 'F/c'])]))
        self.assertEqual(self.noted, [('F/b', 'no estaba')])  # Nothing changed: it was luck, and is noted too.

    def test_many_failures_are_no_bad_luck(self):
        self.assertEqual(self.go({f'F/{n}': n > 3 for n in range(6)})[0], 0); self.assertEqual(json.loads(self.part.read_text())['bien'], ['F/4', 'F/5'])

    def test_without_a_report_nothing_passes_nor_is_remembered(self):
        self.assertEqual(self.go(None)[0], 0); self.assertFalse(self.part.exists())
        self.assertEqual(self.go({'F/a': True, 'F/b': False}, None)[0], 0); self.assertEqual(json.loads(self.part.read_text()), {'bien': ['F/a'], 'mal': {'F/b': 'no estaba'}})

    def test_asked_for_again_all_of_them_pass_and_what_was_left_is_not_looked_at(self):
        self.go({'F/a': True, 'F/b': False}, {'F/b': False})
        self.assertEqual(self.go({'F/a': True, 'F/b': True}, part=False)[:2], (2, [('test', [])]))

    def test_the_second_time_in_a_day_is_said_loud(self):
        def go(flow, now):
            with contextlib.redirect_stdout(io.StringIO()) as said: second(flow, 'no estaba', self.log, now)
            return 'VECES' in said.getvalue()
        self.assertEqual([go('F/a', 1000), go('F/b', 1100), go('F/a', 1200), go('F/a', 1200 + 86401)], [False, False, True, False])
        lines = [json.loads(line) for line in self.log.read_text().splitlines()]
        self.assertEqual((len(lines), lines[0]['recorrido'], lines[0]['motivo'], set(lines[0])), (4, 'F/a', 'no estaba', {'cuando', 'recorrido', 'commit', 'carga', 'motivo'}))

    def test_a_report_is_read_flow_by_flow(self):
        case = lambda name, result: {'nodeType': 'Test Case', 'nodeIdentifier': name, 'result': result}
        said = {'summary': {'startTime': 1, 'finishTime': 9, 'testFailures': [{'testIdentifierString': 'F/b()', 'failureText': 'no'}]},
                'tests': {'testNodes': [{'nodeType': 'Test Plan', 'children': [{'nodeType': 'Test Suite', 'children': [case('F/a()', 'Passed'), case('F/b()', 'Failed'), case('F/c()', 'Skipped')]}]}]}}
        self.assertEqual(outcome('x', lambda command, **_: SimpleNamespace(returncode=0, stdout=json.dumps(said[command[4]]))), ({'F/a': True, 'F/b': False, 'F/c': False}, {'F/b': 'no'}, 8))
        self.assertIsNone(outcome('x', lambda *_, **__: SimpleNamespace(returncode=1, stdout='')))


if __name__ == '__main__': unittest.main()
