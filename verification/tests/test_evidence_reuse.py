"""Delivery selection proves freshness by content, including prior uncommitted work."""
import json
from unittest.mock import patch
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'verification'))
from evidence import coverage_plan, green_reports
from groups import GROUPS, affected_groups


class TestEvidenceReuse(unittest.TestCase):
    def plan(self, before, after, groups=None):
        return coverage_plan(after, [(Path('observed/summary.json'), before, set(groups or GROUPS))])

    def test_shouldComposeValidEvidence_whenGroupsComeFromDifferentRuns(self):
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

    def test_shouldRejectIncompleteEvidence_whenReportsAreMissingOrFailed(self):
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
            current = {'web/main.js': 'same'}
            result = list(green_reports(root, current=current))
            self.assertEqual([path.parent.name for path, _, _ in result], ['partially-green'])
            self.assertEqual(result[0][2], {'core'})
            self.assertEqual(list(green_reports(root, {'node': 'another version'}, current=current)), [])

