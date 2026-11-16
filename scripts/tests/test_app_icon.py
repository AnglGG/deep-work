"""The approved icon is pinned: an old drawing can neither be built nor installed."""
from pathlib import Path
import plistlib
import sys
import tempfile
import unittest

PROJECT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(PROJECT / 'scripts'))
from app_icon import APPROVED_ICON_SOURCE, ICON_SOURCE_KEY, IconNotApproved, ensure_icon, icon_source_hash
from install import BUNDLE_ID, candidate_problems


def bundle(root, source):
    app = root / 'Deep Work.app'
    (app / 'Contents/Resources').mkdir(parents=True)
    (app / 'Contents/Resources/AppIcon.icns').write_bytes(b'icns')
    info = {'CFBundleIdentifier': BUNDLE_ID}
    if source: info[ICON_SOURCE_KEY] = source
    (app / 'Contents/Info.plist').write_bytes(plistlib.dumps(info))
    return app


class TestAppIcon(unittest.TestCase):
    def test_shouldPinTheCommittedIcon_whenIconSourceIsApproved(self):
        self.assertEqual(icon_source_hash(PROJECT), APPROVED_ICON_SOURCE)

    def test_shouldRefuseToBuild_whenIconSourceIsAnOlderDrawing(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'scripts').mkdir()
            (root / 'scripts/icon.swift').write_text('// old drawing')
            with self.assertRaises(IconNotApproved): ensure_icon(root)
            self.assertFalse((root / 'build/AppIcon.icns').exists())

    def test_shouldReuseIcon_onlyWhenItCameFromTheApprovedSource(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'scripts').mkdir()
            (root / 'scripts/icon.swift').write_bytes((PROJECT / 'scripts/icon.swift').read_bytes())
            (root / 'build').mkdir()
            (root / 'build/AppIcon.icns').write_bytes(b'cached')
            (root / 'build/AppIcon.source').write_text(APPROVED_ICON_SOURCE + '\n')
            self.assertEqual(ensure_icon(root), root / 'build/AppIcon.icns')

    def test_shouldRejectCandidate_whenBuiltFromAnotherIcon(self):
        with tempfile.TemporaryDirectory() as directory:
            self.assertEqual(candidate_problems(bundle(Path(directory), APPROVED_ICON_SOURCE)), [])
        with tempfile.TemporaryDirectory() as directory:
            problems = candidate_problems(bundle(Path(directory), '0' * 64))
            self.assertTrue(any('icon source' in problem for problem in problems))
        with tempfile.TemporaryDirectory() as directory:
            problems = candidate_problems(bundle(Path(directory), None))
            self.assertTrue(any('icon source' in problem for problem in problems))


if __name__ == '__main__':
    unittest.main()
