"""Preflight enforces observed quick checks and freshness, not a model's verdict."""
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'verification'))
from inputs import inventory
from preflight import record_review, require_review, valid_review


from preflight_fixture import PreflightFixture

class TestRecordReview(PreflightFixture):
    def test_shouldRejectReview_whenQuickEvidenceIsMissing(self):
        with self.assertRaisesRegex(RuntimeError, 'Falta feedback'):
            self.record()
        self.assertFalse(self.review.exists())

    def test_shouldRequireCurrentRender_whenReviewingUI(self):
        image = self.ready()
        with self.assertRaisesRegex(RuntimeError, 'captura revisada'):
            self.record()
        unrelated = self.root / 'old.png'; unrelated.write_bytes(b'\x89PNG\r\n\x1a\nold')
        with self.assertRaisesRegex(RuntimeError, 'grupo verde vigente'):
            self.record([unrelated])
        self.record([image])
        self.assertEqual(require_review(self.root, inventory(self.root), self.environment), self.review)

    def test_shouldPreserveReviewHistory_whenReviewingTooling(self):
        self.report('quick', ['unit'])
        record_review(self.root, self.review, ['verification/groups.py'], 'Reviewed selection and regressions', [], self.environment)
        self.assertTrue(valid_review(self.review, self.root, inventory(self.root), self.environment))
        with self.assertRaises(FileExistsError):
            record_review(self.root, self.review, ['verification/groups.py'], 'Reviewed', [], self.environment)

