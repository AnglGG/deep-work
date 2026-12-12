"""Old runs shrink to their reusable evidence; recent, current and foreign folders stay whole."""
import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'verification'))
from evidence import green_reports
from retention import prune, prune_safely


def run_name(index):
    return f'20261116-1200{index:02d}-000000-{index:08x}'


class TestRetention(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.worktree = Path(self.directory.name)
        self.runtime = self.worktree / 'verification/runtime'
        self.reviews = self.worktree / 'build/reviews'
        self.reviews.mkdir(parents=True)
        self.runs = []
        for index in range(6):
            run = self.runtime / run_name(index)
            (run / 'swift-desktop/modules').mkdir(parents=True)
            (run / 'swift-desktop/modules/App.swiftmodule').write_bytes(b'x' * 1000)
            (run / 'appearance').mkdir()
            (run / 'appearance/light.png').write_bytes(b'\x89PNG\r\n\x1a\n' + b'x' * 1000)
            (run / 'appearance/report.json').write_text('{}')
            (run / 'summary.json').write_text(json.dumps({
                'snapshotUnchanged': True, 'inputHashes': {'a': 'b'}, 'groups': ['unit'],
                'attempts': [{'unit': {'passed': True, 'checks': 1}}]}))
            self.runs.append(run)
        (self.runs[0] / 'delivery.json').write_text('{}')
        (self.runtime / 'apps/source.app').mkdir(parents=True)
        (self.runtime / 'apps/source.app/binary').write_bytes(b'x')
        (self.runtime / 'music-library-design').mkdir()
        (self.runtime / 'music-library-design/before.png').write_bytes(b'x')

    def tearDown(self):
        self.directory.cleanup()

    def files(self, run):
        return sorted(str(path.relative_to(run)) for path in run.rglob('*') if path.is_file())

    def test_shouldKeepSummariesAndRecentRuns_whenPruningOldRuns(self):
        reused_before = [path for path, _, _ in green_reports(self.runtime, current={'a': 'b'})]
        freed = prune(self.runtime, self.reviews, keep=3)
        for run in self.runs[:3]:
            # Emptied folders go too: only the receipts remain at the run root.
            self.assertEqual(sorted(path.name for path in run.iterdir()),
                             sorted(['summary.json'] + (['delivery.json'] if run == self.runs[0] else [])))
        for run in self.runs[3:]:
            self.assertIn('appearance/light.png', self.files(run))
            self.assertIn('swift-desktop/modules/App.swiftmodule', self.files(run))
        self.assertEqual(freed, 3 * (1000 + 1008 + 2))
        # Green evidence reuse sees exactly the same reports after pruning.
        self.assertEqual([path for path, _, _ in green_reports(self.runtime, current={'a': 'b'})], reused_before)
        self.assertTrue((self.runtime / 'apps/source.app/binary').is_file())
        self.assertTrue((self.runtime / 'music-library-design/before.png').is_file())

    def test_shouldKeepReviewedScreenshot_whenItsRunIsOld(self):
        cited = self.runs[1] / 'appearance/light.png'
        (self.reviews / 'task.json').write_text(json.dumps({'visualEvidence': {str(cited): {'sha256': 'x'}}}))
        (self.reviews / 'broken.json').write_text('{')
        prune(self.runtime, self.reviews, keep=3)
        self.assertEqual(self.files(self.runs[1]), ['appearance/light.png', 'summary.json'])

    def test_shouldNeverTouchCurrentRun_whenItIsNotAmongTheNewest(self):
        prune(self.runtime, self.reviews, keep=3, current=self.runs[0])
        self.assertIn('appearance/light.png', self.files(self.runs[0]))
        self.assertEqual(self.files(self.runs[1]), ['summary.json'])

    def test_shouldReportWithoutDeleting_whenDryRun(self):
        freed = prune(self.runtime, self.reviews, keep=3, dry_run=True)
        self.assertGreater(freed, 0)
        self.assertIn('appearance/light.png', self.files(self.runs[0]))

    def test_shouldNotRaise_whenRuntimeCannotBeRead(self):
        prune_safely(self.worktree / 'missing/runtime', current=self.runs[5])
        broken = self.worktree / 'file'
        broken.write_text('')
        prune_safely(broken, current=self.runs[5])


if __name__ == '__main__':
    unittest.main()
