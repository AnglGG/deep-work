"""Preflight enforces observed quick checks and freshness, not a model's verdict."""
import contextlib
import io
import json
from pathlib import Path
import sys
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'verification'))
from groups import GROUPS, feedback_groups
from inputs import inventory
from preflight import record_review, require_review, valid_review
import check


from preflight_fixture import PreflightFixture

class TestPreflight(PreflightFixture):
    def test_shouldInvalidateReview_whenInputsEnvironmentOrRenderChange(self):
        image = self.ready(); self.record([image])
        self.assertFalse(valid_review(self.review, self.root, inventory(self.root), {'test': 'another'}))
        original = image.read_bytes(); image.write_bytes(b'changed render')
        self.assertFalse(valid_review(self.review, self.root, inventory(self.root), self.environment))
        image.write_bytes(original)
        self.source.write_text('changed source')
        self.assertFalse(valid_review(self.review, self.root, inventory(self.root), self.environment))

    def test_shouldInvalidateReview_whenQuickReportFails(self):
        image = self.ready(); self.record([image])
        report = self.root / 'verification/runtime/quick/summary.json'
        data = json.loads(report.read_text()); data['attempts'][0]['progress-ui']['passed'] = False
        report.write_text(json.dumps(data))
        self.assertFalse(valid_review(self.review, self.root, inventory(self.root), self.environment))

    def test_shouldInvalidateReview_whenVisualReportIsDeleted(self):
        image = self.ready(); self.record([image])
        (self.root / 'verification/runtime/visual/summary.json').unlink()
        self.assertFalse(valid_review(self.review, self.root, inventory(self.root), self.environment))

    def test_shouldRejectDelivery_whenReviewIsMissing(self):
        with patch.object(check, 'PROJECT', self.root), \
             patch.object(check, 'environment_signature', return_value=self.environment), \
             patch('execute_check.subprocess.run') as runner, \
             patch.object(sys, 'argv', ['check']), contextlib.redirect_stdout(io.StringIO()):
            with self.assertRaisesRegex(RuntimeError, 'No se han iniciado grupos costosos'):
                check.main()
            runner.assert_not_called()

    def test_shouldLimitGroups_whenSelectingFeedback(self):
        quick = feedback_groups(['web/calendar/calendar-view.js'])
        self.assertEqual(set(quick), {'unit', 'calendar-ui'})
        prepared = feedback_groups(['web/calendar/calendar-view.js'], visual=True)
        self.assertEqual(set(prepared), {'unit', 'calendar-ui', 'calendar-appearance'})
        self.assertNotIn('calendar', prepared)
        self.assertNotIn('core', prepared)
        self.assertIn('youtube-appearance', feedback_groups(['web/main.js'], visual=True))
