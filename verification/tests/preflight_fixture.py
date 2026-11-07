"""Preflight enforces observed quick checks and freshness, not a model's verdict."""
import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'verification'))
from inputs import inventory
from preflight import record_review, require_review, valid_review


class PreflightFixture(unittest.TestCase):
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

