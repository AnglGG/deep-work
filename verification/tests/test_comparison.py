"""Exercise verdicts and measurement order without Xcode or a production service."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

project = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(project / 'verification'), str(project / 'scripts')]
from compare import require_fixed_workload
from comparison import benchmark, expect_failure, require_reduction, mutate, Unproven
from runner_unit import count_tests
from swift_module_runner import read_checks


class ComparisonTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.names = ['setup', 'behavior']

    def report(self, root, *, passed, name='behavior', visible=0, restore=False):
        data = dict(passed=passed, error='' if passed else f'Error Domain={name} Code=1', checks=[dict(name='setup', passed=True), dict(name=name, passed=passed)],
                    windowCountVisible=visible, verification=dict(becameActive=False),
                    nativeAudio=dict(outputMuted=True))
        (root / ('native-restore.json' if restore else 'native-module.json')).write_text(json.dumps(data))

    def test_only_the_expected_red_counts(self):
        def run(root):
            self.report(root, passed=False)
            raise subprocess.CalledProcessError(1, 'harness')
        expect_failure(run, self.root / 'expected', 'behavior', self.names)
        for key, names in [('wrong', self.names), ('behavior', self.names * 2), ('behavior', ['behavior'])]:
            with self.assertRaises(Unproven):
                expect_failure(run, self.root / 'bad', key, names)

    def test_green_setup_failure_crash_or_window_never_prove_a_regression(self):
        def run(root):
            if root.name == 'green':
                return self.names
            if root.name != 'compiler':
                self.report(root, passed=False, visible=int(root.name == 'window'))
            raise subprocess.CalledProcessError(-6 if root.name == 'crash' else 1, 'harness')
        for label, error in [('green', Unproven), ('compiler', subprocess.CalledProcessError),
                             ('crash', subprocess.CalledProcessError), ('window', ValueError)]:
            with self.subTest(label=label), self.assertRaises(error):
                expect_failure(run, self.root / label, 'behavior', self.names)

    def test_a_later_check_or_unrelated_reason_cannot_explain_the_exit(self):
        def run(root):
            self.report(root, passed=False)
            path = root / 'native-module.json'
            data = json.loads(path.read_text())
            if root.name == 'later':
                data['checks'].append(dict(name='more', passed=True))
            else:
                data['error'] = 'setup failed'
            path.write_text(json.dumps(data))
            raise subprocess.CalledProcessError(1, 'harness')
        for label in ('later', 'unrelated'):
            with self.assertRaises(Unproven):
                expect_failure(run, self.root / label, 'behavior', self.names + ['more'])

    def test_restore_and_visual_evidence_are_required(self):
        self.report(self.root, passed=True)
        self.report(self.root, passed=True, restore=True, visible=1)
        with self.assertRaises(ValueError):
            read_checks(self.root, restore=True)
        with self.assertRaises(ValueError):
            read_checks(self.root, visual=True)
        self.report(self.root, passed=True, restore=True)
        self.assertEqual(read_checks(self.root, restore=True),
                         self.names + ['native-restore.json::' + name for name in self.names])

    def test_balanced_pairs_and_preserved_check_sequence(self):
        order, pairs = [], []
        def run(directory):
            order.append(directory.name.split('-')[0])
            return self.names
        runs = dict(base=run, current=run)
        benchmark(runs, self.root, self.names, pairs)
        self.assertEqual(len(pairs), 6)
        self.assertEqual(order, ['base', 'current', 'current', 'base'] * 3)
        for name, result in [('fewer', self.names[:1]), ('order', self.names[::-1])]:
            target = self.root / name
            target.mkdir()
            with self.assertRaises(Unproven):
                benchmark(dict(base=run, current=lambda _: result), target, self.names, [])

    def test_target_is_not_rounded_or_proven_by_noisy_data(self):
        passing = dict(base=100000, current=30000)
        miss = dict(base=100000, current=30001)
        require_reduction([passing] * 6, 70)
        with self.assertRaises(Unproven):
            require_reduction([miss] * 6, 70)
        require_reduction([passing] * 5 + [dict(base=135000, current=30000)], 70)
        for rows in [[passing] * 5 + [miss], [passing] * 5, [passing] * 7,
                     [passing] * 5 + [dict(base=99999, current=30000)],
                     [passing] * 5 + [dict(base=100000, current=22000)],
                     [passing] * 5 + [dict(base=140000, current=29000)]]:
            with self.assertRaises(ValueError):
                require_reduction(rows, 70)

    def test_speed_comparison_pins_assertions_fixtures_and_faults_to_the_base(self):
        suite = self.root / 'tests'
        suite.mkdir()
        spec = {'tests': {'harness': 'tests'}}
        pinned = suite / 'regressions.json'
        pinned.write_text('[]')
        require_fixed_workload(self.root, spec, pinned, ['Rules.swift'])
        for path in ['tests/GroupChecks.swift', 'tests/Fixture.swift', 'tests/input.json',
                     'tests/regressions.json']:
            with self.assertRaises(ValueError):
                require_fixed_workload(self.root, spec, pinned, [path])
        with self.assertRaises(ValueError):
            require_fixed_workload(self.root, spec, self.root / 'one-fault.json', [])

    def test_only_a_unique_compiled_source_can_be_mutated(self):
        file = self.root / 'File.swift'
        file.write_text('foo foo bar')
        case = dict(source=file.name, before='bar', after='baz')
        for patch in [dict(before='foo'), dict(before='absent'), dict(after='bar'), dict(source='other.swift')]:
            with self.assertRaises(ValueError):
                mutate(self.root, [file], {**case, **patch})
        self.assertEqual(mutate(self.root, [file], case), (file, 'foo foo bar'))
        self.assertEqual(file.read_text(), 'foo foo baz')

    def test_empty_or_skipped_tests_cannot_pass(self):
        self.assertEqual(count_tests('Ran 2 tests in 0.1s\n\nOK\n'), 2)
        self.assertEqual(count_tests('# tests 3\n# pass 3\n', node=True), 3)
        for output in ['Ran 0 tests in 0.1s\nOK', 'Ran 1 test in 0.1s\nOK (skipped=1)',
                       '# tests 0\n# pass 0', '# tests 3\n# pass 2\n# skipped 1']:
            with self.assertRaises(ValueError):
                count_tests(output, node=output.startswith('#'))


    def test_nested_restore_is_counted_but_does_not_hide_a_later_parent_failure(self):
        def run(root):
            self.report(root, passed=True, name='reload', restore=True)
            self.report(root, passed=False)
            raise subprocess.CalledProcessError(1, 'harness')
        self.report(self.root, passed=True, name='reload', restore=True)
        self.report(self.root, passed=True)
        names = read_checks(self.root)
        self.assertEqual(names, self.names + ['native-restore.json::setup', 'native-restore.json::reload'])
        (self.root / 'native-restore.json').unlink()
        self.assertNotEqual(read_checks(self.root), names)
        expect_failure(run, self.root / 'red', 'behavior', names)

    def test_child_failure_and_its_parent_exit_identify_one_regression(self):
        from comparison import checked_candidate
        parent = 'Independent process reloads edited history'
        child = 'native-restore.json::reload'
        names = ['setup', parent, 'native-restore.json::setup', child]

        def run(root):
            self.report(root, passed=False, name=parent)
            if root.name != 'missing':
                self.report(root, passed=False, name='reload', restore=True)
            raise subprocess.CalledProcessError(1, 'harness')

        expect_failure(run, self.root / 'expected', child, names)
        candidate = self.root / 'candidate'
        candidate.mkdir()
        with self.assertRaisesRegex(Unproven, child):
            checked_candidate(run, names)(candidate)
        with self.assertRaises(Unproven):
            expect_failure(run, self.root / 'missing', parent, names)
        for parent in ['unrelated', 'Independent reopening keeps cleared result and review draft empty']:
            names[1] = parent
            with self.assertRaises(Unproven):
                expect_failure(run, self.root / parent, child, names)

    def test_red_candidate_is_a_miss_only_for_a_recorded_assertion(self):
        from comparison import checked_candidate
        def run(root):
            if root.name == 'red':
                self.report(root, passed=False)
            raise subprocess.CalledProcessError(1, 'harness')
        checked = checked_candidate(run, self.names)
        for directory, failure in [('red', Unproven), ('setup', subprocess.CalledProcessError)]:
            root = self.root / directory
            root.mkdir()
            with self.assertRaises(failure):
                checked(root)

    def test_resource_changes_make_the_benchmark_inconclusive(self):
        suite = self.root / 'tests'
        suite.mkdir()
        pinned = suite / 'regressions.json'
        pinned.write_text('[]')
        for group, path in [('swift-desktop', 'web/index.html'), ('swift-desktop', 'vendor/mediaremote-adapter/a'),
                            ('swift-desktop', 'scripts/deep-work-history.py'),
                            ('swift-sound-adapter', 'music/song.mp3')]:
            spec = {'tests': {'harness': 'tests', 'group': group}}
            with self.subTest(group=group, path=path), self.assertRaises(ValueError):
                require_fixed_workload(self.root, spec, pinned, [path])
