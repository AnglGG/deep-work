"""Delivery selection proves freshness by content, including prior uncommitted work."""
import json
import contextlib
import io
from unittest.mock import patch
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'verification'))
import check as delivery_check
from inputs import inventory
from evidence import coverage_plan, green_reports
from groups import GROUPS, affected_groups


class VerifiedImpactTests(unittest.TestCase):
    def plan(self, before, after, groups=None):
        return coverage_plan(after, [(Path('observed/summary.json'), before, set(groups or GROUPS))])

    def test_unchanged_tree_requires_only_fresh_unit_guards(self):
        plan = self.plan({'web/progress/progress-view.js': 'one'}, {'web/progress/progress-view.js': 'one'})
        self.assertEqual(plan['groups'], ['unit'])
        self.assertEqual(plan['missingGroups'], [])
        self.assertEqual(set(plan['reusedGroups']), set(GROUPS) - {'unit'})

    def test_history_presentation_does_not_execute_calendar_or_audio(self):
        plan = self.plan({'web/progress/progress-view.js': 'old'}, {'web/progress/progress-view.js': 'new'})
        self.assertEqual(plan['groups'], ['unit', 'core', 'appearance', 'progress-ui'])
        self.assertIn('calendar', plan['reusedGroups'])
        self.assertIn('native-audio', plan['reusedGroups'])
        # Persistence/compensation remains an actual integration, not a view concern.
        self.assertIn('calendar', affected_groups(['web/progress/progress-actions.js']))

    def test_library_presentation_reuses_unrelated_groups_but_shared_css_does_not(self):
        for path, required in [
            ('web/sound/youtube-library.css', ['unit', 'youtube-appearance', 'motion', 'youtube-library', 'youtube']),
            ('web/sound/youtube-library-view.js', ['unit', 'youtube-appearance', 'youtube-library', 'youtube']),
        ]:
            with self.subTest(path=path):
                plan = self.plan({path: 'old'}, {path: 'new'})
                self.assertEqual(set(plan['groups']), set(required))
                for group in ['calendar', 'premium-dial', 'stopwatch', 'native-audio']:
                    self.assertIn(group, plan['reusedGroups'])
        self.assertIn('calendar-appearance', affected_groups(['web/style.css']))
        self.assertIn('youtube-library', affected_groups(['web/sound/youtube-library.js']))

    def test_dirty_files_additions_deletions_and_unknowns_are_not_hidden_by_git(self):
        before = {'web/progress/progress-view.js': 'already-dirty'}
        after = {'web/progress/progress-view.js': 'next-edit', 'web/session/duration-dial.js': 'new'}
        plan = self.plan(before, after)
        self.assertIn('core', plan['groups'])
        self.assertIn('premium-dial', plan['groups'])
        self.assertIn('core', self.plan(before, {})['groups'])
        for name in ['web/new-unknown.js', 'web/state/access.js', 'web/shared/protocol.js',
                     'web/main.js', 'verification/groups.py', 'verification/check.py',
                     'verification/evidence.py', 'verification/runner.py', 'scripts/build.sh']:
            self.assertEqual(self.plan(before, {**before, name: 'new'})['groups'], list(GROUPS), name)

    def test_separate_observed_groups_can_cover_a_delivery_without_a_full_repeat(self):
        old = {'web/progress/progress-view.js': 'old', 'web/sound/sound.js': 'same'}
        current = {**old, 'web/progress/progress-view.js': 'new'}
        reports = [(Path('scoped/summary.json'), current, {'unit', 'core', 'appearance', 'progress-ui'}),
                   (Path('full/summary.json'), old, set(GROUPS))]
        self.assertEqual(coverage_plan(current, reports)['missingGroups'], [])
        self.assertEqual(coverage_plan(current, reports)['groups'], ['unit'])
        # A later sound edit still requires its consumers, even after the history task.
        later = {**current, 'web/sound/sound.js': 'changed'}
        required = coverage_plan(later, reports)['groups']
        self.assertIn('audio', required)
        self.assertIn('youtube-shuffle', required)
        self.assertNotIn('core', required)

    def test_missing_or_failed_evidence_never_certifies_an_untested_group(self):
        self.assertEqual(coverage_plan({'web/main.js': 'source'}, [])['groups'], list(GROUPS))
        plan = self.plan({'web/main.js': 'same'}, {'web/main.js': 'same'}, {'unit'})
        self.assertEqual(plan['groups'], list(GROUPS))
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            def report(name, **patch):
                path = root / name / 'summary.json'
                path.parent.mkdir()
                data = {'passed': True, 'snapshotUnchanged': True, 'sourcesUnchanged': False,
                        'inputHashes': {'web/main.js': 'same'}, 'groups': ['core'],
                        'attempts': [{'core': {'passed': True, 'checks': 1}}]}
                data.update(patch)
                path.write_text(json.dumps(data))
            report('good')  # Frozen green input is valid even if the live tree later changed.
            report('failed', passed=False, attempts=[{'core': {'passed': False, 'checks': 0}}])
            report('partially-green', passed=False, groups=['core', 'audio'],
                   attempts=[{'core': {'passed': True, 'checks': 1}, 'audio': {'passed': False, 'checks': 0}}])
            report('changed-snapshot', snapshotUnchanged=False)
            report('missing-result', attempts=[{}])
            report('failed-attempt', attempts=[{'core': {'passed': True}}, {'core': {'passed': False}}])
            bad = root / 'bad-json'; bad.mkdir(); (bad / 'summary.json').write_text('{')
            result = list(green_reports(root))
            self.assertEqual([path.parent.name for path, _, _ in result], ['partially-green', 'good'])
            self.assertEqual(result[0][2], {'core'})
            self.assertEqual(list(green_reports(root, {'node': 'another version'})), [])

    def test_cli_closes_partial_failure_without_repeating_green_groups(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            scenario = root / 'web/session/tests/scenarios/custom-session.js'
            scenario.parent.mkdir(parents=True)
            scenario.write_text('old expectation')
            before = inventory(root)
            runtime = root / 'verification/runtime'
            seed = runtime / '001-partial'; seed.mkdir(parents=True)
            environment = {'test': 'isolated'}
            failed = {'passed': False, 'snapshotUnchanged': True, 'sourcesUnchanged': True,
                      'environment': environment, 'inputHashes': before, 'groups': list(GROUPS),
                      'attempts': [{group: {'passed': group != 'custom',
                                            'checks': 0 if group == 'custom' else 1}
                                    for group in GROUPS}]}
            original = json.dumps(failed)
            (seed / 'summary.json').write_text(original)
            scenario.write_text('corrected expectation')
            unit = runtime / '001-unit'; unit.mkdir()
            unit_report = {**failed, 'passed': True, 'inputHashes': inventory(root), 'groups': ['unit'],
                           'attempts': [{'unit': {'passed': True, 'checks': 1}}]}
            (unit / 'summary.json').write_text(json.dumps(unit_report))
            from preflight import record_review
            record_review(root, root / 'build/reviews/custom.json', ['web/session/tests/scenarios/custom-session.js'],
                          'Reviewed the corrected custom expectation', [], environment)
            recorded = []

            def runner(command, **kwargs):
                selected = command[command.index('--result-file') + 2:]
                recorded.extend(selected)
                output = runtime / '002-corrected'; output.mkdir()
                report = {**failed, 'passed': True, 'inputHashes': inventory(root),
                          'groups': selected,
                          'attempts': [{group: {'passed': True, 'checks': 1} for group in selected}]}
                summary = output / 'summary.json'; summary.write_text(json.dumps(report))
                Path(command[command.index('--result-file') + 1]).write_text(json.dumps({'summary': str(summary)}))

            with patch.object(delivery_check, 'PROJECT', root), \
                 patch.object(delivery_check, 'environment_signature', return_value=environment), \
                 patch.object(delivery_check.subprocess, 'run', side_effect=runner), \
                 patch.object(sys, 'argv', ['check']), contextlib.redirect_stdout(io.StringIO()):
                delivery_check.main()
            self.assertEqual(recorded, ['unit', 'custom'])
            receipt = json.loads((runtime / '002-corrected/delivery.json').read_text())
            self.assertTrue(receipt['deliveryReady'])
            self.assertEqual(receipt['executedGroups'], ['unit', 'custom'])
            self.assertEqual(set(receipt['reusedGroups']), set(GROUPS) - {'unit'})
            self.assertEqual(receipt['reusedGroups']['core'], str(seed / 'summary.json'))
            self.assertEqual((seed / 'summary.json').read_text(), original)
            # Once custom passed on these inputs, only the mandatory unit gate remains.
            self.assertEqual(coverage_plan(inventory(root), green_reports(runtime, environment))['groups'], ['unit'])

    def test_cli_certifies_only_matching_inputs_and_never_hides_a_selection_race(self):
        for edit_during_selection in [False, True]:
            with self.subTest(edit_during_selection=edit_during_selection), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                web = root / 'web/progress/progress-view.js'
                web.parent.mkdir(parents=True)
                web.write_text('current presentation')
                runtime = root / 'verification/runtime'
                seed = runtime / 'seed'; seed.mkdir(parents=True)
                environment = {'test': 'isolated'}
                before = inventory(root)
                base = {'passed': True, 'snapshotUnchanged': True, 'sourcesUnchanged': True,
                        'environment': environment, 'inputHashes': before, 'groups': list(GROUPS),
                        'attempts': [{group: {'passed': True, 'checks': 1} for group in GROUPS}]}
                (seed / 'summary.json').write_text(json.dumps(base))
                recorded = []
                def runner(command, **kwargs):
                    # This fake tests the delivery CLI contract, not application behavior.
                    selected = command[command.index('--result-file') + 2:]
                    recorded.extend(selected)
                    if edit_during_selection: web.write_text('changed after selection')
                    output = runtime / 'executed'; output.mkdir()
                    report = {**base, 'inputHashes': inventory(root), 'groups': selected,
                              'attempts': [{group: {'passed': True, 'checks': 1} for group in selected}]}
                    summary = output / 'summary.json'; summary.write_text(json.dumps(report))
                    Path(command[command.index('--result-file') + 1]).write_text(json.dumps({'summary': str(summary)}))
                with patch.object(delivery_check, 'PROJECT', root), \
                     patch.object(delivery_check, 'environment_signature', return_value=environment), \
                     patch.object(delivery_check.subprocess, 'run', side_effect=runner), \
                     patch.object(sys, 'argv', ['check']), contextlib.redirect_stdout(io.StringIO()):
                    if edit_during_selection:
                        with self.assertRaisesRegex(RuntimeError, 'después de seleccionar'):
                            delivery_check.main()
                        self.assertFalse((runtime / 'executed/delivery.json').exists())
                    else:
                        delivery_check.main()
                        receipt = json.loads((runtime / 'executed/delivery.json').read_text())
                        self.assertTrue(receipt['deliveryReady'])
                        self.assertEqual(receipt['executedGroups'], ['unit'])
                        self.assertIn('calendar', receipt['reusedGroups'])
                self.assertEqual(recorded, ['unit'])


if __name__ == '__main__':
    unittest.main()
