"""Delivery selection proves freshness by content, including prior uncommitted work."""
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'verification'))
from evidence import coverage_plan, green_reports
from groups import GROUPS, affected_groups


class TestEvidence(unittest.TestCase):
    def plan(self, before, after, groups=None):
        return coverage_plan(after, [(Path('observed/summary.json'), before, set(groups or GROUPS))])

    def test_shouldReuseEvidence_whenInputsAreUnchanged(self):
        plan = self.plan({'web/progress/progress-view.js': 'one'}, {'web/progress/progress-view.js': 'one'})
        self.assertEqual(plan['groups'], ['unit'])
        self.assertEqual(plan['missingGroups'], [])
        self.assertEqual(set(plan['reusedGroups']), set(GROUPS) - {'unit'})

    def test_shouldExcludeUnrelatedGroups_whenHistoryPresentationChanges(self):
        plan = self.plan({'web/progress/progress-view.js': 'old'}, {'web/progress/progress-view.js': 'new'})
        self.assertEqual(plan['groups'], ['unit', 'core', 'appearance', 'progress-ui'])
        self.assertIn('calendar', plan['reusedGroups'])
        self.assertIn('native-audio', plan['reusedGroups'])
        # Persistence/compensation remains an actual integration, not a view concern.
        self.assertIn('calendar', affected_groups(['web/progress/progress-actions.js']))

    def test_shouldReuseUnrelatedEvidence_whenLibraryPresentationChanges(self):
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

    def test_shouldInvalidateEvidence_whenAnyInputChanges(self):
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

