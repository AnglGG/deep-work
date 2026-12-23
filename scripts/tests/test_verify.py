"""Which groups a change selects, and that a compiled module is reused only while its inputs are the same."""
from pathlib import Path
import sys
import tempfile
import unittest

PROJECT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(PROJECT / 'scripts'))
import swift_targets
from swift_targets import compile_once, load, ordered
from verify import affected, all_groups, alone, run_suite


class TestSelection(unittest.TestCase):
    modules = load(PROJECT)

    def groups(self, *paths): return affected(paths, self.modules)

    def test_a_source_selects_its_module_and_every_user(self):
        groups = self.groups('native-swift/Tasks/Domain/apis/domain_to_domain/TaskItem.swift')
        self.assertEqual({'swift-tasks-domain', 'swift-tasks-adapter', 'swift-tasks-ui', 'swift-desktop'} - set(groups), set())
        self.assertNotIn('swift-planner-ui', groups)

    def test_a_check_selects_only_its_own_suite_and_unit(self):
        self.assertEqual(self.groups('native-swift/Tasks/Domain/tests/main.swift'), ['unit', 'swift-tasks-domain'])
        self.assertEqual(self.groups('native-swift/Session/Domain/tests/persistence/main.swift'), ['unit', 'swift-history-persistence'])

    def test_documents_select_only_unit_and_tools_everything(self):
        self.assertEqual(self.groups('AGENTS.md', 'docs/LOCAL-CONTROL.md'), ['unit'])
        self.assertEqual(self.groups(), [])
        self.assertEqual(self.groups('integrations/t3/dwt3/report.py'), ['unit'])
        self.assertEqual(self.groups('ios/Core/Sources/PhoneCore/Sample.swift'), ['unit'])
        self.assertEqual(self.groups('scripts/swift_targets.py'), all_groups(self.modules))
        self.assertEqual(self.groups('native-swift/Gone/module.json'), all_groups(self.modules))

    def test_one_part_alone_only_when_its_group_is_named(self):
        self.assertIsNone(alone('sync', ['swift-desktop'], self.modules)); self.assertIsNone(alone(None, [], self.modules))
        for groups in ([], ['swift-desktop', 'unit'], ['swift-shell']): self.assertIn('unset CHECKS_ONLY', alone('sync', groups, self.modules))

    def test_dependencies_come_first(self):
        names = ordered(self.modules, ['DesktopComposition'])
        for name in names:
            for dependency in self.modules[name]['dependencies']: self.assertLess(names.index(dependency), names.index(name))


class TestTogether(unittest.TestCase):
    def share(self, part=':', report='$made'):
        """Two processes over four parts of two checks each, as `inTurns` shares them; `part` is what each one does besides."""
        with tempfile.TemporaryDirectory() as name:
            folder, binary = Path(name) / 'grupo', Path(name) / 'programa'
            folder.mkdir()
            binary.write_text(f'''#!/bin/zsh
print -n "uno\ndos\ntres\ncuatro" > $CHECKS_TURNS/partes; made=0; failed=""
for n in 0 1 2 3; do
  (set -C; : > $CHECKS_TURNS/$n) 2>/dev/null || continue
  {part}; echo "parte $n"; made=$((made + 2)); echo 2 > $CHECKS_TURNS/$n.hecha; sleep 0.02
done
python3 - $1/native-module${{CHECKS_PART:+-$CHECKS_PART}}.json {report} "$failed" <<'P'
import json, sys
checks = [{{'name': str(n), 'passed': True}} for n in range(int(sys.argv[2]))] + ([{{'name': 'la que falla', 'passed': False, 'part': sys.argv[3]}}] if sys.argv[3] else [])
json.dump({{'checks': checks, 'passed': not sys.argv[3], 'verification': {{'becameActive': False}}, 'windowCountVisible': 0}}, open(sys.argv[1], 'w'))
P
''')
            binary.chmod(0o700)
            with (folder / 'log.txt').open('w') as log: count = run_suite(binary, folder, log, 2)
            return count, sorted((folder / 'log.txt').read_text().split('\n')), (folder / 'turnos').exists()

    def fails(self, said, **how):
        with self.assertRaises(RuntimeError) as raised: self.share(**how)
        self.assertIn(said, str(raised.exception))
        return str(raised.exception)

    def test_each_part_is_done_once_and_every_log_is_kept(self):
        self.assertEqual(self.share(), (8, ['', 'parte 0', 'parte 1', 'parte 2', 'parte 3'], False))

    def test_a_process_that_dies_names_its_part_and_how_to_repeat_it(self):
        self.assertIn('CHECKS_ONLY=tres zsh scripts/verify.sh grupo', self.fails('[tres] terminó con 7', part='[ $n = 2 ] && exit 7'))

    def test_a_check_that_fails_names_its_part(self):
        self.assertIn('CHECKS_ONLY=dos ', self.fails('[dos] la que falla', part='[ $n = 1 ] && failed=dos'))

    def test_a_part_left_out_is_not_a_pass(self):
        self.fails('se hicieron 3 partes de 4; faltan: tres', part='[ $n = 2 ] && exit 0')

    def test_a_report_with_fewer_checks_than_were_made_is_not_a_pass(self):
        self.fails('hicieron 8 comprobaciones y los informes traen 2', report='1')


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
