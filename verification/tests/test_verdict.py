"""One failed repetition must not disappear behind an older successful run."""
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from evidence import coverage_plan, green_reports


class VerdictTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name) / "verification/runtime"
        self.root.mkdir(parents=True)
        self.inputs = {'web/progress/progress-view.js': 'a', 'web/sound/sound.js': 'b'}
        self.write('01', [True])

    def write(self, name, results, **fields):
        folder = self.root / name
        folder.mkdir()
        data = dict(groups=['core', 'audio'], inputHashes=self.inputs, snapshotUnchanged=True,
                    environment={'machine': 'mac'}, repetitions=len(results), attempts=[
                        {'core': {'passed': value, 'checks': 1}, 'audio': {'passed': True, 'checks': 2}}
                        for value in results])
        (folder / 'summary.json').write_text(json.dumps({**data, **fields}))

    def reused(self):
        return coverage_plan(self.inputs, green_reports(self.root, {'machine': 'mac'}, current=self.inputs))['reusedGroups']

    def test_latest_compatible_failure_blocks_only_that_group_until_rechecked(self):
        self.write('02', [True, False], inputHashes={**self.inputs, 'web/sound/sound.js': 'different'})
        self.assertNotIn('core', self.reused())
        self.assertIn('audio', self.reused())
        self.write('03', [True])
        self.assertIn('03', self.reused()['core'])

    def test_irrelevant_failure_does_not_discard_proof(self):
        self.write('02', [False], inputHashes={**self.inputs, 'web/progress/progress-view.js': 'other'})
        self.write('03', [False], environment={'machine': 'other'})
        self.assertIn('01', self.reused()['core'])

    def test_empty_attempts_or_zero_checks_cannot_certify_any_selected_group(self):
        for index, attempts in enumerate([[], [{}], [{'core': {'passed': True, 'checks': 0}}]]):
            self.write(f'1{index}', [True], attempts=attempts)
            self.assertEqual(self.reused(), {})
            self.write(f'1{index}a', [True])

    def test_missing_repetition_cannot_certify_any_selected_group(self):
        self.write('02', [True], repetitions=2)
        self.assertEqual(self.reused(), {})

    def test_interruption_blocks_only_selected_groups_until_completed(self):
        from runner import main  # Load the CLI runtime before its workers.
        from runner_execution import publish_summary
        folder = self.root / '02'
        folder.mkdir()
        marker = dict(groups=['core'], inputHashes=self.inputs, environment={'machine': 'mac'},
                      pending=True, attempts=[], repetitions=2)
        publish_summary(folder, marker)
        self.assertEqual(list(self.reused()), ['audio'])
        publish_summary(folder, {**marker, 'pending': False, 'snapshotUnchanged': True,
                                 'attempts': [{'core': {'passed': True, 'checks': 2}}] * 2})
        self.assertIn('02', self.reused()['core'])

    def test_truncated_result_never_exposes_prior_success(self):
        self.write('02', [False])
        (self.root / '02/summary.json').write_text('{"passed":')
        self.assertEqual(self.reused(), {})

    def test_interrupted_capture_blocks_the_attempted_group(self):
        import runner
        from runner_execution import verify
        with patch.object(runner, 'PROJECT', self.root.parents[1]), \
                patch('runner_execution.capture', side_effect=KeyboardInterrupt), \
                self.assertRaises(KeyboardInterrupt):
            verify(['core'], None)
        self.assertEqual(list(self.reused()), ['audio'])
