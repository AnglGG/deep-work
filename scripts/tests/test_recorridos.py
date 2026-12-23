"""The iPhone's flows are not repeated over the same content, and only over the same."""
import contextlib
import io
from pathlib import Path
import subprocess
import sys
import tempfile
from types import SimpleNamespace
import unittest

PROJECT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(PROJECT / 'scripts'))
from recorridos import APP, clean, once, sources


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


if __name__ == '__main__': unittest.main()
