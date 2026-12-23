"""Which groups a change selects, and that a compiled module is reused only while its inputs are the same."""
from pathlib import Path
import sys
import tempfile
import unittest

PROJECT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(PROJECT / 'scripts'))
import swift_targets
from swift_targets import compile_once, load, ordered
from verify import affected, all_groups


class TestSelection(unittest.TestCase):
    modules = load(PROJECT)

    def groups(self, *paths): return affected(paths, self.modules)

    def test_a_source_selects_its_module_and_every_user(self):
        groups = self.groups('native-swift/Tasks/Domain/apis/domain_to_domain/TaskItem.swift')
        self.assertEqual({'swift-tasks-domain', 'swift-tasks-adapter', 'swift-tasks-ui', 'swift-desktop'} - set(groups), set())
        self.assertNotIn('swift-planner-ui', groups)

    def test_a_check_selects_only_its_own_suite(self):
        self.assertEqual(self.groups('native-swift/Tasks/Domain/tests/main.swift'), ['swift-tasks-domain'])
        self.assertEqual(self.groups('native-swift/Session/Domain/tests/persistence/main.swift'), ['swift-history-persistence'])

    def test_documents_select_nothing_and_tools_everything(self):
        self.assertEqual(self.groups('AGENTS.md', 'docs/LOCAL-CONTROL.md'), [])
        self.assertEqual(self.groups('integrations/t3/dwt3/report.py'), ['unit'])
        self.assertEqual(self.groups('scripts/swift_targets.py'), all_groups(self.modules))
        self.assertEqual(self.groups('native-swift/Gone/module.json'), all_groups(self.modules))

    def test_dependencies_come_first(self):
        names = ordered(self.modules, ['DesktopComposition'])
        for name in names:
            for dependency in self.modules[name]['dependencies']: self.assertLess(names.index(dependency), names.index(name))


class TestReuse(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        self.addCleanup(setattr, swift_targets, 'SHARED', swift_targets.SHARED)
        swift_targets.SHARED = str(self.root / 'shared')

    def make(self, checkout, key, command='echo built > lib'):
        folder = self.root / checkout
        folder.mkdir(exist_ok=True)
        return compile_once(folder, [folder / 'lib'], key, ['sh', '-c', command])

    def test_rebuilds_when_the_key_changes_and_never_keeps_a_failure(self):
        self.assertTrue(self.make('a', '1'))
        self.assertFalse(self.make('a', '1'))
        with self.assertRaises(RuntimeError): self.make('a', '2', 'false')
        self.assertTrue(self.make('a', '2'))

    def test_another_checkout_copies_it_unless_the_copy_is_damaged(self):
        self.make('a', '1')
        self.assertFalse(self.make('b', '1', 'false'))
        self.assertEqual((self.root / 'b/lib').read_text(), 'built\n')
        (self.root / 'shared/1/lib').write_text('damaged')
        self.assertTrue(self.make('c', '1'))


if __name__ == '__main__': unittest.main()
