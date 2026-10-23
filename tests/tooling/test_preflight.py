"""Preflight enforces observed quick checks and freshness, not a model's verdict."""
import contextlib
import io
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'verification'))
from groups import GROUPS, feedback_groups
from inputs import inventory
from preflight import record_review, require_review, valid_review
import check


class PreflightTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.environment = {'test': 'isolated'}
        self.source = self.root / 'web/progress/progress-view.js'
        self.source.parent.mkdir(parents=True)
        self.source.write_text('current view')
        self.review = self.root / 'build/reviews/task.json'

    def report(self, name, groups, passed=True):
        directory = self.root / 'verification/runtime' / name
        directory.mkdir(parents=True)
        data = {'passed': passed, 'snapshotUnchanged': True, 'environment': self.environment,
                'inputHashes': inventory(self.root), 'groups': groups,
                'attempts': [{group: {'passed': passed, 'checks': 1} for group in groups}]}
        (directory / 'summary.json').write_text(json.dumps(data))
        return directory

    def ready(self):
        self.report('quick', ['unit', 'progress-ui'])
        directory = self.report('visual', ['appearance'])
        image = directory / 'appearance/screen.png'; image.parent.mkdir(); image.write_bytes(b'\x89PNG\r\n\x1a\nrendered fixture')
        return image

    def record(self, images=None):
        return record_review(self.root, self.review, ['web/progress/progress-view.js'],
                             'Reviewed chart keyboard/focus and rendered states', images or [], self.environment)

    def test_missing_quick_evidence_cannot_record_a_review(self):
        with self.assertRaisesRegex(RuntimeError, 'Falta feedback'):
            self.record()
        self.assertFalse(self.review.exists())

    def test_ui_requires_render_evidence_from_a_current_green_group(self):
        image = self.ready()
        with self.assertRaisesRegex(RuntimeError, 'captura revisada'):
            self.record()
        unrelated = self.root / 'old.png'; unrelated.write_bytes(b'\x89PNG\r\n\x1a\nold')
        with self.assertRaisesRegex(RuntimeError, 'grupo verde vigente'):
            self.record([unrelated])
        self.record([image])
        self.assertEqual(require_review(self.root, inventory(self.root), self.environment), self.review)

    def test_source_environment_or_render_changes_invalidate_the_record(self):
        image = self.ready(); self.record([image])
        self.assertFalse(valid_review(self.review, self.root, inventory(self.root), {'test': 'another'}))
        original = image.read_bytes(); image.write_bytes(b'changed render')
        self.assertFalse(valid_review(self.review, self.root, inventory(self.root), self.environment))
        image.write_bytes(original)
        self.source.write_text('changed source')
        self.assertFalse(valid_review(self.review, self.root, inventory(self.root), self.environment))

    def test_deleted_or_failed_quick_report_cannot_support_the_review(self):
        image = self.ready(); self.record([image])
        report = self.root / 'verification/runtime/quick/summary.json'
        data = json.loads(report.read_text()); data['attempts'][0]['progress-ui']['passed'] = False
        report.write_text(json.dumps(data))
        self.assertFalse(valid_review(self.review, self.root, inventory(self.root), self.environment))

    def test_missing_visual_report_invalidates_a_previously_recorded_render(self):
        image = self.ready(); self.record([image])
        (self.root / 'verification/runtime/visual/summary.json').unlink()
        self.assertFalse(valid_review(self.review, self.root, inventory(self.root), self.environment))

    def test_tooling_review_needs_no_invented_visual_check_and_cannot_overwrite_history(self):
        self.report('quick', ['unit'])
        record_review(self.root, self.review, ['verification/groups.py'], 'Reviewed selection and regressions', [], self.environment)
        self.assertTrue(valid_review(self.review, self.root, inventory(self.root), self.environment))
        with self.assertRaises(FileExistsError):
            record_review(self.root, self.review, ['verification/groups.py'], 'Reviewed', [], self.environment)

    def test_delivery_rejects_missing_review_before_starting_the_runner(self):
        with patch.object(check, 'PROJECT', self.root), \
             patch.object(check, 'environment_signature', return_value=self.environment), \
             patch.object(check.subprocess, 'run') as runner, \
             patch.object(sys, 'argv', ['check']), contextlib.redirect_stdout(io.StringIO()):
            with self.assertRaisesRegex(RuntimeError, 'No se han iniciado grupos costosos'):
                check.main()
            runner.assert_not_called()

    def test_feedback_selection_is_finite_and_does_not_include_integration(self):
        quick = feedback_groups(['web/calendar/calendar-view.js'])
        self.assertEqual(set(quick), {'unit', 'calendar-ui'})
        prepared = feedback_groups(['web/calendar/calendar-view.js'], visual=True)
        self.assertEqual(set(prepared), {'unit', 'calendar-ui', 'calendar-appearance'})
        self.assertNotIn('calendar', prepared)
        self.assertNotIn('core', prepared)
        self.assertIn('youtube-appearance', feedback_groups(['web/main.js'], visual=True))


if __name__ == '__main__': unittest.main()
