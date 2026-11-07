from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from swift_harness_sources import harness_sources


class HarnessSourcesTests(unittest.TestCase):
    def test_shouldCompileMirrors_whenOtherSuitesAreNested(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            for name in ['main.swift', 'Fixture.swift', 'features/play/api/PlayTests.swift',
                         'diagnostics/main.swift', 'diagnostics/Probe.swift',
                         'features/independent/main.swift', 'features/independent/Other.swift']:
                source = root / name
                source.parent.mkdir(parents=True, exist_ok=True)
                source.write_text('// fixture\n')
            self.assertEqual([str(path.relative_to(root)) for path in harness_sources(root)],
                             ['Fixture.swift', 'features/play/api/PlayTests.swift', 'main.swift'])
            self.assertEqual(len(harness_sources(root / 'diagnostics')), 2)
